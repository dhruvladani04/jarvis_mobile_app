import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/skill.dart';

/// Downloads the news file.
class DigestClient {
  DigestClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.rounds = 1,
    this.wait = const Duration(seconds: 5),
    this.limit = const Duration(seconds: 45),
  }) : _client = client ?? http.Client();

  static final mainUrl = Uri.parse(
    'https://raw.githubusercontent.com/dhruvladani04/news-digest/main/data/latest.json',
  );
  static final backupUrl = Uri.parse(
    'https://dhruv-daily-news-digest.netlify.app/data/latest.json',
  );

  final http.Client _client;
  final Duration timeout;

  /// How often to go through both addresses, with a [wait] in between.
  final int rounds;
  final Duration wait;

  /// For everything together. Kotlin stops a background brief after 60 seconds.
  final Duration limit;

  /// Tries the main address, then the backup, in each round.
  Future<String> fetch() async {
    final clock = Stopwatch()..start();
    for (var round = 1; round <= rounds; round++) {
      if (round > 1) {
        if (clock.elapsed + wait >= limit) break;
        await Future<void>.delayed(wait);
      }
      for (final url in [mainUrl, backupUrl]) {
        final left = limit - clock.elapsed;
        if (left <= Duration.zero) break;
        try {
          final response = await _client
              .get(url)
              .timeout(left < timeout ? left : timeout);
          if (response.statusCode == 200) {
            return utf8.decode(response.bodyBytes);
          }
        } on Exception {
          // No connection, too slow or unreadable: try the next address.
        }
      }
    }
    throw const SkillException(
      "Couldn't get the news. Check your internet connection and try again.",
    );
  }
}
