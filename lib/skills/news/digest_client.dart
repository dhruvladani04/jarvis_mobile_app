import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/skill.dart';

/// Downloads the news file.
class DigestClient {
  DigestClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  static final mainUrl = Uri.parse(
    'https://raw.githubusercontent.com/dhruvladani04/news-digest/main/data/latest.json',
  );
  static final backupUrl = Uri.parse(
    'https://dhruv-daily-news-digest.netlify.app/data/latest.json',
  );

  final http.Client _client;
  final Duration timeout;

  /// Tries the main address, then the backup once.
  Future<String> fetch() async {
    for (final url in [mainUrl, backupUrl]) {
      try {
        final response = await _client.get(url).timeout(timeout);
        if (response.statusCode == 200) return utf8.decode(response.bodyBytes);
      } on Exception {
        // No connection, too slow or unreadable: try the next address.
      }
    }
    throw const SkillException(
      "Couldn't get the news. Check your internet connection and try again.",
    );
  }
}
