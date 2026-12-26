import '../../core/skill.dart';
import 'digest.dart';

const storiesPerSection = 3;

/// A sentence longer than this is too long to follow by ear.
const _longestSentence = 350;

Script buildNewsScript(Digest digest) => Script(
  date: digest.date,
  generatedAt: digest.generatedAt,
  segments: [
    const Segment('Greeting', ["Dhruv, today's news brief is ready."]),
    for (final sector in digest.sectors)
      Segment(sector.name, [
        '${sector.name}. ${_storyCount(sector.count)}.',
        for (final story in sector.top.take(storiesPerSection))
          ..._storyLines(story),
      ]),
    const Segment('Closing', ["That's your brief. Have a good day."]),
  ],
);

String _storyCount(int count) => switch (count) {
  0 => 'No stories',
  1 => '1 story',
  _ => '$count stories',
};

List<String> _storyLines(Story story) {
  final title = cleanTitle(story);
  final summary = cleanSummary(story.summary);
  return [
    if (title.isNotEmpty) title,
    if (summary != null && summary != title) summary,
  ];
}

final _webAddress = RegExp(
  r'https?://\S+|\bwww\.\S+|\b[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}/\S*',
);
final _cutOff = RegExp(r'…|\.{3}');
final _cutOffEnding = RegExp(r'[\s,;:]*(?:\[\s*(?:…|\.{3})\s*\]|…|\.{3})\s*$');
final _hackerNewsPrefix = RegExp(r'^(?:Ask|Show|Tell|Launch) HN:\s*');
final _hackerNewsStats = RegExp(r'^\d+ points?\b.*\bcomments?\b');

/// The title without web addresses, a cut-off ending or the outlet's name.
String cleanTitle(Story story) {
  var title = _tidySpaces(story.title.replaceAll(_webAddress, ''))
      .replaceFirst(_cutOffEnding, '')
      .replaceFirst(_hackerNewsPrefix, '');
  if (story.source.isNotEmpty) {
    title = title.replaceFirst(
      RegExp('\\s+[-–—|]\\s+${RegExp.escape(story.source)}\$'),
      '',
    );
  }
  return title;
}

/// The first complete sentence worth reading aloud, or null if there is none.
String? cleanSummary(String summary) {
  for (final sentence in _sentences(_tidySpaces(summary))) {
    if (sentence.length <= _longestSentence &&
        !sentence.contains(_webAddress) &&
        !sentence.contains(_cutOff) &&
        !sentence.contains(_hackerNewsStats) &&
        !_endsInsideQuote(sentence) &&
        !_looksLikeMenu(sentence)) {
      return sentence;
    }
  }
  return null;
}

/// Some feeds cut a summary off without any "…".
bool _endsInsideQuote(String sentence) =>
    '“'.allMatches(sentence).length > '”'.allMatches(sentence).length;

/// Website menus end up in some summaries: "Archive Submissions Search ...".
bool _looksLikeMenu(String sentence) {
  final words = sentence.split(' ');
  final capitalised = words.where((w) => w.startsWith(RegExp('[A-Z]'))).length;
  return words.length >= 10 && capitalised > words.length * 0.7;
}

/// Also drops invisible characters that some feeds put inside words.
String _tidySpaces(String text) => text
    .replaceAll(RegExp('[\u200b-\u200d\u2060\ufeff]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The end of a sentence: punctuation, then a space and a new beginning.
final _sentenceEnd = RegExp(
  r'''[.!?…]["'”’)\]]*\s+(?=["'“‘(\[]?[\p{Lu}\d])''',
  unicode: true,
);

/// "Mr. Smith", "U.S. Navy" and "J. K. Rowling" are not sentence ends.
final _abbreviation = RegExp(
  r'''(?:^|[\s("'“‘.])(?:Mr|Mrs|Ms|Dr|Prof|St|Jr|Sr|Gen|Sen|Rep|Gov|Lt|Col|No|vs|[A-Z])$''',
);

Iterable<String> _sentences(String text) sync* {
  var start = 0;
  for (final end in _sentenceEnd.allMatches(text)) {
    if (text[end.start] == '.' &&
        _abbreviation.hasMatch(text.substring(start, end.start))) {
      continue;
    }
    yield text.substring(start, end.end).trim();
    start = end.end;
  }
  if (start < text.length) yield text.substring(start);
}
