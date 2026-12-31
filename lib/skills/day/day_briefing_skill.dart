import '../../core/clock.dart';
import '../../core/jarvis_channel.dart';
import '../../core/skill.dart';
import 'weather_client.dart';

const maxEvents = 5;

/// Today's weather, and what is left in the calendar.
class DayBriefingSkill implements Skill {
  DayBriefingSkill({
    WeatherClient? weather,
    this.jarvis = const JarvisChannel(),
    this.limit = const Duration(seconds: 5),
  }) : _weather = weather ?? WeatherClient();

  static const skillId = 'day_briefing';
  static const section = 'My day';

  final WeatherClient _weather;
  final JarvisChannel jarvis;

  /// For the weather and the calendar each.
  final Duration limit;

  @override
  String get id => skillId;

  @override
  String get displayName => section;

  @override
  Future<Script> prepare(SkillContext ctx) async {
    final lines = await this.lines();
    if (lines.isEmpty) {
      throw SkillException(
        await _isSetUp()
            ? "Couldn't get the weather or your calendar. Try again."
            : 'Choose your city in Settings, or allow the calendar in '
                  'Phone setup, to hear about your day.',
      );
    }
    return Script(
      date: ctx.todayInIndia,
      generatedAt: ctx.now.toIso8601String(),
      segments: [Segment(section, lines)],
    );
  }

  /// What there is to say. Leaves out what isn't set up or doesn't work, so it
  /// can be empty, but it never fails.
  Future<List<String>> lines() async {
    final parts = await Future.wait([_try(_weatherLines), _try(_eventLines)]);
    return [for (final part in parts) ...part];
  }

  Future<List<String>> _try(Future<List<String>> Function() part) async {
    try {
      return await part().timeout(limit);
    } catch (_) {
      // Whatever it is, the news matters more.
      return const [];
    }
  }

  Future<bool> _isSetUp() async {
    try {
      return await jarvis.getCity() != null ||
          await jarvis.getTodaysEvents() != null;
    } catch (_) {
      return true;
    }
  }

  Future<List<String>> _weatherLines() async {
    final city = await jarvis.getCity();
    if (city == null) return const [];
    return weatherLines(city.name, await _weather.today(city));
  }

  Future<List<String>> _eventLines() async {
    final events = await jarvis.getTodaysEvents();
    return events == null ? const [] : eventLines(events);
  }
}

List<String> weatherLines(String city, Weather weather) => [
  'Today in $city, the high is ${_degrees(weather.high)} '
      'and the low is ${_degrees(weather.low)}.',
  if (weather.rainChance case final chance?)
    'The chance of rain is $chance percent.',
];

String _degrees(double celsius) {
  final degrees = celsius.round();
  return '${degrees < 0 ? 'minus ' : ''}${degrees.abs()} '
      '${degrees.abs() == 1 ? 'degree' : 'degrees'}';
}

List<String> eventLines(List<CalendarEvent> events) => [
  switch (events.length) {
    0 => 'You have nothing left in your calendar today.',
    1 => 'You have 1 event left today.',
    > maxEvents =>
      'You have ${events.length} events left today. '
          'Here are the first $maxEvents.',
    _ => 'You have ${events.length} events left today.',
  },
  for (final event in events.take(maxEvents))
    '${_when(event)}, ${_title(event.title)}',
];

String _when(CalendarEvent event) => switch (event.time) {
  null => 'All day',
  _ when event.started => 'Now',
  final time => 'At ${amPm(time)}',
};

String _title(String title) {
  final text = title.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? 'an event without a title.' : '$text.';
}
