import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Why there is no answer, in a sentence that JARVIS can say.
class GeminiException implements Exception {
  const GeminiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// An answer, and whether Gemini tried to open a page for it and could.
typedef GeminiReply = ({String text, bool triedPage, bool readPage});

/// Asks Google's Gemini over REST. The key only ever goes into a header.
class GeminiClient {
  GeminiClient({
    http.Client? client,
    this.limit = const Duration(seconds: 20),
    this.wait = const Duration(seconds: 1),
  }) : _client = client ?? http.Client();

  /// Stable, and free of charge on the free tier (checked 31 December 2026).
  static const model = 'gemini-3.5-flash-lite';

  static final url = Uri.https(
    'generativelanguage.googleapis.com',
    '/v1beta/models/$model:generateContent',
  );

  final http.Client _client;

  /// For everything together, with the second try.
  final Duration limit;

  /// Before the second try after a server error.
  final Duration wait;

  /// The answer to [contents], or a [GeminiException]. With [readPages], Gemini
  /// can open the web addresses in [contents]. With [schema], the answer is JSON
  /// in that shape. [spent] is the part of [limit] that is already gone.
  Future<GeminiReply> generate({
    required String key,
    required String instructions,
    required List<Map<String, Object>> contents,
    bool readPages = false,
    Map<String, Object>? schema,
    Duration spent = Duration.zero,
  }) async {
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': instructions},
        ],
      },
      'contents': contents,
      if (readPages)
        'tools': [
          {'url_context': <String, Object>{}},
        ],
      'generationConfig': {
        'maxOutputTokens': 500,
        if (schema != null)
          'responseFormat': {
            'text': {'mimeType': 'APPLICATION_JSON', 'schema': schema},
          },
      },
    });
    final http.Response response;
    try {
      response = await _post(key, body).timeout(limit - spent);
    } on TimeoutException {
      throw const GeminiException(
        'Gemini took too long to answer. Please try again.',
      );
    } on Exception {
      throw const GeminiException(
        "I can't reach Gemini. Check your internet connection.",
      );
    }
    return _read(response);
  }

  Future<http.Response> _post(String key, String body) async {
    Future<http.Response> post() => _client.post(
      url,
      headers: {'x-goog-api-key': key, 'Content-Type': 'application/json'},
      body: body,
    );
    final response = await post();
    if (response.statusCode < 500) return response;
    await Future<void>.delayed(wait);
    return post();
  }

  static GeminiReply _read(http.Response response) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final problem = switch (response.statusCode) {
      200 => null,
      429 =>
        'The free limit of Gemini is used up for now. Please try again later.',
      >= 500 => 'Gemini has a problem right now. Please try again later.',
      401 || 403 => _badKey,
      _ when text.contains('API_KEY_INVALID') => _badKey,
      _ => "Gemini couldn't answer that.",
    };
    if (problem != null) throw GeminiException(problem);

    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const GeminiException(_empty);
    }
    if (json case {'promptFeedback': {'blockReason': String _}}) {
      throw const GeminiException(_blocked);
    }
    if (json case {'candidates': [final Map candidate, ...]}) {
      final answer = [
        if (candidate case {'content': {'parts': final List parts}})
          for (final part in parts)
            if (part case {'text': final String text}
                when part['thought'] != true)
              text,
      ].join().trim();
      final reason = candidate['finishReason'];
      final pages = [
        if (candidate case {
          'urlContextMetadata': {'urlMetadata': final List pages},
        })
          for (final page in pages)
            if (page case {'urlRetrievalStatus': final String status}) status,
      ];
      GeminiReply reply(String text) => (
        text: text,
        triedPage: pages.isNotEmpty,
        readPage: pages.contains('URL_RETRIEVAL_STATUS_SUCCESS'),
      );
      if (reason == 'MAX_TOKENS') return reply(_wholeSentences(answer));
      if (reason != null && reason != 'STOP') {
        throw const GeminiException(_blocked);
      }
      if (answer.isNotEmpty) return reply(answer);
    }
    throw const GeminiException(_empty);
  }

  /// Without the sentence that was cut off.
  static String _wholeSentences(String text) {
    final end = text.lastIndexOf(RegExp(r'[.!?](?=\s)'));
    if (end < 0) throw const GeminiException(_empty);
    return text.substring(0, end + 1);
  }

  static const _badKey =
      "Gemini doesn't accept your key. Check it in Settings.";
  static const _blocked = "Gemini won't answer that one.";
  static const _empty = 'Gemini gave no answer. Try asking in another way.';
}
