import 'clock.dart';

/// Something JARVIS can do. A skill only builds text: it never touches the
/// alarm or the speech engine.
abstract class Skill {
  String get id;
  String get displayName;

  /// Throws a [SkillException] if there is nothing to say.
  Future<Script> prepare(SkillContext ctx);
}

class SkillContext {
  const SkillContext({required this.now});

  final DateTime now;

  /// Today's date in India (always UTC+5:30), as YYYY-MM-DD.
  String get todayInIndia => india(now).toIso8601String().substring(0, 10);
}

/// What JARVIS will say, and which day it belongs to.
class Script {
  const Script({
    required this.date,
    required this.generatedAt,
    required this.segments,
    this.stories = const [],
  });

  final String date;
  final String generatedAt;
  final List<Segment> segments;

  /// What there is to know about the news in [segments].
  final List<StoryDetails> stories;
}

/// A news story in the script, for questions about it.
class StoryDetails {
  const StoryDetails({
    required this.number,
    required this.section,
    required this.title,
    this.summary = '',
    this.source = '',
    this.link,
  });

  /// The same number as in [Segment.stories].
  final int number;
  final String section;
  final String title;
  final String summary;
  final String source;

  /// The page of the story itself, if the news file has it.
  final String? link;
}

/// One part of a script. Each line is spoken as one utterance.
class Segment {
  const Segment(this.section, this.lines, {this.stories = const []});

  final String section;
  final List<String> lines;

  /// The number of the story that each line belongs to, or null for a line
  /// outside a story. Empty if there are no stories.
  final List<int?> stories;
}

/// Why a skill has nothing to say. [message] is shown on screen as it is.
class SkillException implements Exception {
  const SkillException(this.message);

  final String message;

  @override
  String toString() => message;
}
