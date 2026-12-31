import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import '../core/clock.dart';

/// The time and days of the morning brief. Kotlin keeps them and works out the
/// rest, so this only shows and sends them.
class ScheduleSection extends StatefulWidget {
  const ScheduleSection({
    super.key,
    required this.jarvis,
    required this.status,
    required this.run,
  });

  final JarvisChannel jarvis;
  final JarvisStatus status;

  /// Runs a channel call, then reloads the status and shows any error.
  final Future<void> Function(Future<void> Function() action) run;

  @override
  State<ScheduleSection> createState() => _ScheduleSectionState();
}

class _ScheduleSectionState extends State<ScheduleSection> {
  bool _saving = false;
  late final String _timeBefore;

  @override
  void initState() {
    super.initState();
    _timeBefore = widget.status.firstCheck;
  }

  Future<void> _chooseTime() async {
    final [hour, minute] = widget.status.firstCheck.split(':');
    final time = await showTimePicker(
      context: context,
      helpText: 'First check, India time',
      initialTime: TimeOfDay(hour: int.parse(hour), minute: int.parse(minute)),
    );
    if (time == null) return;
    final text = [
      time.hour,
      time.minute,
    ].map((n) => '$n'.padLeft(2, '0')).join(':');
    if (text == widget.status.firstCheck) return;
    await _save(text, widget.status.days);
  }

  Future<void> _save(String firstCheck, List<int> days) async {
    // Until the new days are back, another tap would start from the old ones.
    setState(() => _saving = true);
    await widget.run(() => widget.jarvis.saveSchedule(firstCheck, days));
    if (mounted) setState(() => _saving = false);
  }

  void _toggle(int weekday) {
    final days = widget.status.days;
    _save(
      widget.status.firstCheck,
      days.contains(weekday)
          ? [...days.where((d) => d != weekday)]
          : ([...days, weekday]..sort()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final next = status.nextCheck;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: const Text('First check'),
          subtitle: Text('${amPm(status.firstCheck)}, India time'),
          trailing: const Icon(Icons.edit),
          onTap: _saving ? null : _chooseTime,
        ),
        if (status.firstCheck != _timeBefore &&
            status.playedToday &&
            next != null)
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(
              "Today's brief has already played. "
              'The new time starts on ${day(next)}.',
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            children: [
              for (var weekday = 1; weekday <= 7; weekday++)
                FilterChip(
                  label: Text(dayName(weekday)),
                  selected: status.days.contains(weekday),
                  // The last day stays on.
                  onSelected:
                      _saving ||
                          (status.days.length == 1 &&
                              status.days.contains(weekday))
                      ? null
                      : (_) => _toggle(weekday),
                ),
            ],
          ),
        ),
        ListTile(
          title: Text(
            'Reads aloud until ${amPm(status.aloudUntil)}. '
            'After that, a notification. '
            'Stops at ${amPm(status.lastCheckAt)}.',
          ),
        ),
      ],
    );
  }
}
