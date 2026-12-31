import '../../core/skill.dart';
import '../day/day_briefing_skill.dart';
import 'digest.dart';

const storiesPerSection = 3;

/// For a story you want to know more about.
const _longestSummary = 4;

/// A sentence longer than this is too long to follow by ear.
const _longestSentence = 350;

Script buildNewsScript(Digest digest, {List<String> dayLines = const []}) {
  // The stories are numbered through the whole brief.
  final details = <StoryDetails>[];
  Segment section(Sector sector) {
    final lines = ['${sector.name}. ${_storyCount(sector.count)}.'];
    final stories = <int?>[null];
    for (final story in pickStories(sector)) {
      final storyLines = _storyLines(story);
      final number = details.length + 1;
      details.add(
        StoryDetails(
          number: number,
          section: sector.name,
          title: cleanTitle(story),
          summary: _cleanSentences(story.summary)
              .take(_longestSummary)
              .join(' '),
          source: story.source,
          link: story.directLink,
        ),
      );
      lines.addAll(storyLines);
      stories.addAll([for (final _ in storyLines) number]);
    }
    return Segment(sector.name, lines, stories: stories);
  }

  return Script(
    date: digest.date,
    generatedAt: digest.generatedAt,
    segments: [
      const Segment('Greeting', ["Dhruv, today's news brief is ready."]),
      for (final sector in digest.sectors) section(sector),
      if (dayLines.isNotEmpty) Segment(DayBriefingSkill.section, dayLines),
      const Segment('Closing', ["That's your brief. Have a good day."]),
    ],
    stories: details,
  );
}

/// The first stories of a section, with only one about each topic. There are
/// fewer if the section runs out.
List<Story> pickStories(Sector sector) {
  final topics = <String>{};
  return sector.top
      .where((story) => story.topic.isEmpty || topics.add(story.topic))
      .take(storiesPerSection)
      .toList();
}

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
    if (summary != null && !_saysTheSame(title, summary)) summary,
  ];
}

final _word = RegExp(r'[\p{L}\d]+', unicode: true);

/// True if most words of the two are the same, so hearing both is a repeat.
bool _saysTheSame(String title, String summary) {
  Set<String> words(String text) => {
    for (final match in _word.allMatches(text.toLowerCase())) match[0]!,
  };
  final a = words(title);
  final b = words(summary);
  return 2 * a.intersection(b).length >= 0.68 * (a.length + b.length);
}

/// What news agencies put before a headline: "GLOBAL-MARKETS/ (UPDATE 5, PIX):"
/// and then "GLOBAL MARKETS-" or "UPDATE 5-".
final _wireCode = RegExp(r'^[A-Z\d-]+/(?:[A-Z\d-]*\s*\([^)]*\))?\s*:\s*');
final _wireLabel = RegExp(
  r'^(?:(?:UPDATE|WRAPUP|REFILE|CORRECTED)(?: \d+)?|[A-Z]+ MARKETS|FOREX|'
  r'PRECIOUS|METALS)-\s*(?=\S)',
);
final _contact = RegExp(
  r'[\w.+-]+@[\w-]+\.\w|'
  r'(?:\+\d{1,3}[\s.-]?)?(?:\(\d{2,4}\)|\b\d{2,4})[\s.-]*\d{3,4}[\s.-]\d{3,4}\b|'
  r'\+\d{8,}|'
  r'\bfor (?:more|further) information,? (?:please )?contact\b',
  caseSensitive: false,
);
final _linkText = RegExp(r'^Download PDF here\s+');
final _webAddress = RegExp(
  r'https?://\S+|\bwww\.\S+|\b[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}/\S*',
);
final _cutOff = RegExp(r'…|\.{3}');
final _cutOffEnding = RegExp(r'[\s,;:]*(?:\[\s*(?:…|\.{3})\s*\]|…|\.{3})\s*$');
final _hackerNewsPrefix = RegExp(r'^(?:Ask|Show|Tell|Launch) HN:\s*');
final _hackerNewsStats = RegExp(r'^\d+ points?\b.*\bcomments?\b');

/// The title without wire codes, web addresses, a cut-off ending or the outlet's
/// name.
String cleanTitle(Story story) {
  var title = _withoutWireCode(
    _tidySpaces(story.title.replaceAll(_webAddress, '')),
  ).replaceFirst(_cutOffEnding, '').replaceFirst(_hackerNewsPrefix, '');
  if (story.source.isNotEmpty) {
    title = title.replaceFirst(
      RegExp('\\s+[-–—|]\\s+${RegExp.escape(story.source)}\$'),
      '',
    );
  }
  return title;
}

/// The first complete sentence worth reading aloud, or null if there is none.
String? cleanSummary(String summary) => _cleanSentences(summary).firstOrNull;

Iterable<String> _cleanSentences(String summary) sync* {
  for (var sentence in _sentences(_withoutWireCode(_tidySpaces(summary)))) {
    sentence = sentence.replaceFirst(_linkText, '');
    if (sentence.length <= _longestSentence &&
        !sentence.contains(_webAddress) &&
        !sentence.contains(_contact) &&
        !sentence.contains(_cutOff) &&
        !sentence.contains(_hackerNewsStats) &&
        !_endsInsideQuote(sentence) &&
        !_looksLikeMenu(sentence)) {
      yield sentence;
    }
  }
}

String _withoutWireCode(String text) =>
    text.replaceFirst(_wireCode, '').replaceFirst(_wireLabel, '');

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
