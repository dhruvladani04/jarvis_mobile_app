const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The time in India, whatever the phone's time zone. India has no summer time.
DateTime india(DateTime t) =>
    t.toUtc().add(const Duration(hours: 5, minutes: 30));

/// 09:30:05
String clock(DateTime t) =>
    [t.hour, t.minute, t.second].map((n) => '$n'.padLeft(2, '0')).join(':');

/// Thu 31 Dec
String day(DateTime t) {
  const months = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];
  return '${dayName(t.weekday)} ${t.day} ${months[t.month - 1]}';
}

/// Thu 31 Dec, 09:30:05
String dayAndClock(DateTime t) => '${day(t)}, ${clock(t)}';

/// Mon for 1, Sun for 7.
String dayName(int weekday) => _days[weekday - 1];

/// 2:00 PM for '14:00'
String amPm(String time) {
  final [hour, minute] = time.split(':');
  final h = int.parse(hour);
  return '${h % 12 == 0 ? 12 : h % 12}:$minute ${h < 12 ? 'AM' : 'PM'}';
}

/// 'Every day except Sunday', for the weekdays in [days].
String daysInWords(List<int> days) {
  const names = [
    ...['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'],
    ...['Saturday', 'Sunday'],
  ];
  final chosen = [
    for (var day = 1; day <= 7; day++)
      if (days.contains(day)) names[day - 1],
  ];
  return switch (chosen) {
    _ when chosen.length == 7 => 'Every day',
    _ when chosen.length == 6 =>
      'Every day except ${names.firstWhere((n) => !chosen.contains(n))}',
    _ when chosen.length == 5 && chosen.last == 'Friday' => 'Monday to Friday',
    [final only] => 'Every $only',
    [...final first, final last] => '${first.join(', ')} and $last',
    [] => 'Never',
  };
}

/// 'today', 'tomorrow' or 'on Monday', in India, seen from [now].
String startDay(DateTime start, DateTime now) {
  DateTime date(DateTime t) {
    final local = india(t);
    return DateTime.utc(local.year, local.month, local.day);
  }

  final days = date(start).difference(date(now)).inDays;
  return switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    _ => daysInWords([india(start).weekday]).replaceFirst('Every', 'on'),
  };
}
