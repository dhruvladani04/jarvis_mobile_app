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
