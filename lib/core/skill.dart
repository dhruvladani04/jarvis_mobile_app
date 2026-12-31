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
  String get todayInIndia => now
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .substring(0, 10);
}

/// What JARVIS will say, and which day it belongs to.
class Script {
  const Script({
    required this.date,
    required this.generatedAt,
    required this.segments,
  });

  final String date;
  final String generatedAt;
  final List<Segment> segments;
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
