import 'dart:convert';

/// The news file, reduced to what the brief needs.
class Digest {
  const Digest({
    required this.date,
    required this.generatedAt,
    required this.sectors,
  });

  /// Throws a [FormatException] if the file doesn't have the expected shape.
  factory Digest.parse(String body) {
    final json = jsonDecode(body);
    if (json
        case {
          'date': final String date,
          'generated_at': final String generatedAt,
          'sectors': final List<Object?> sectors,
        }
        when sectors.isNotEmpty) {
      return Digest(
        date: date,
        generatedAt: generatedAt,
        sectors: sectors.map(Sector._fromJson).toList(),
      );
    }
    throw const FormatException('Not a news digest');
  }

  final String date;
  final String generatedAt;
  final List<Sector> sectors;
}

class Sector {
  const Sector({required this.name, required this.count, required this.top});

  factory Sector._fromJson(Object? json) {
    if (json case {
      'name': final String name,
      'count': final int count,
      'top': final List<Object?> top,
    }) {
      return Sector(
        name: name,
        count: count,
        top: top.map(Story._fromJson).toList(),
      );
    }
    throw const FormatException('Not a news section');
  }

  final String name;
  final int count;
  final List<Story> top;
}

class Story {
  const Story({
    required this.title,
    this.summary = '',
    this.source = '',
    this.topic = '',
    this.links = const [],
  });

  factory Story._fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Not a news story');
    String text(String key) => switch (json[key]) {
      final String value => value,
      _ => '',
    };
    return Story(
      title: text('title'),
      summary: text('summary'),
      source: text('source'),
      topic: text('topic'),
      links: [
        text('url'),
        if (json['also_links'] case final List others)
          for (final other in others)
            if (other case {'url': final String url}) url,
      ],
    );
  }

  final String title;
  final String summary;
  final String source;

  /// Shared by stories about the same event. Empty for a story on its own.
  final String topic;

  /// Its own address, then those of other sources for the same story.
  final List<String> links;

  /// The first address that leads to the page itself. Google News only has
  /// redirects, which Gemini can't follow.
  String? get directLink {
    for (final link in links) {
      final uri = Uri.tryParse(link);
      if (uri != null &&
          (uri.isScheme('https') || uri.isScheme('http')) &&
          uri.host.contains('.') &&
          uri.host != 'news.google.com') {
        return link;
      }
    }
    return null;
  }
}
