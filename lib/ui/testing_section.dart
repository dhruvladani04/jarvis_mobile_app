import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import '../core/clock.dart';

const testSentences = [
  'Dhruv, this is JARVIS. The locked phone test is working.',
  'This is the second sentence, so you have time to reach the pause button.',
  'If you pause now, I will start again from the beginning of this sentence.',
  'That is the end of the test. Have a good day.',
];

/// The test schedule, the test alarms and the alarm details.
class TestingSection extends StatefulWidget {
  const TestingSection({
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
  State<TestingSection> createState() => _TestingSectionState();
}

class _TestingSectionState extends State<TestingSection> {
  bool _pretendMissing = false;
  bool _neverAloud = false;

  void _setAlarm(Duration delay) =>
      widget.run(() => widget.jarvis.scheduleAlarm(delay, testSentences));

  @override
  Widget build(BuildContext context) {
    final JarvisChannel jarvis = widget.jarvis;
    final status = widget.status;
    return ExpansionTile(
      title: const Text('Testing'),
      subtitle: const Text('Try the schedule and the alarm'),
      children: [
        ExpansionTile(
          title: const Text('Test schedule'),
          subtitle: Text(switch (status.nextTestCheck) {
            final next? when status.testOn => 'Next check at ${clock(next)}',
            _ => "Fast checks that don't change the real schedule",
          }),
          children: [
            CheckboxListTile(
              title: const Text("Pretend the news isn't out for 2 checks"),
              value: _pretendMissing,
              onChanged: (value) => setState(() => _pretendMissing = value!),
            ),
            CheckboxListTile(
              title: const Text("Pretend it's after 10:30"),
              value: _neverAloud,
              onChanged: (value) => setState(() => _neverAloud = value!),
            ),
            FilledButton.tonal(
              onPressed: () => widget.run(
                () => jarvis.startTestSchedule(
                  pretendMissing: _pretendMissing ? 2 : 0,
                  neverAloud: _neverAloud,
                ),
              ),
              child: const Text('Start in 2 minutes'),
            ),
            TextButton(
              onPressed: status.testOn
                  ? () => widget.run(jarvis.stopTestSchedule)
                  : null,
              child: const Text('Stop test schedule'),
            ),
          ],
        ),
        FilledButton.tonal(
          onPressed: () => _setAlarm(const Duration(minutes: 3)),
          child: const Text('Test in 3 minutes'),
        ),
        FilledButton.tonal(
          onPressed: () => _setAlarm(const Duration(minutes: 30)),
          child: const Text('Test in 30 minutes'),
        ),
        FilledButton.tonal(
          onPressed: () => widget.run(
            () => jarvis.scheduleBackgroundBrief(const Duration(minutes: 2)),
          ),
          child: const Text('Test in background'),
        ),
        OutlinedButton(
          onPressed: () => widget.run(jarvis.cancelAlarm),
          child: const Text('Cancel'),
        ),
        ListTile(
          title: const Text('Alarm'),
          subtitle: Text(_alarmText(status.scheduledAt)),
        ),
        ListTile(
          title: const Text('Notifications'),
          subtitle: Text(_allowed(status.notificationsAllowed)),
          trailing: status.notificationsAllowed
              ? null
              : TextButton(
                  onPressed: () => widget.run(jarvis.requestNotifications),
                  child: const Text('Allow'),
                ),
        ),
        ListTile(
          title: const Text('Exact alarms'),
          subtitle: Text(_allowed(status.exactAlarmsAllowed)),
        ),
        ListTile(
          title: const Text('Last alarm'),
          subtitle: Text(_lastText(status)),
          trailing: IconButton(
            onPressed: () => widget.run(() async {}),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ),
      ],
    );
  }

  static String _allowed(bool allowed) => allowed ? 'Allowed' : 'Not allowed';

  static String _alarmText(DateTime? at) {
    if (at == null) return 'Not set';
    final overdue = DateTime.now().difference(at) > const Duration(minutes: 1);
    return overdue
        ? 'Was set for ${clock(at)} but has not fired'
        : 'Set for ${clock(at)}';
  }

  static String _lastText(JarvisStatus status) {
    final firedAt = status.lastFiredAt;
    if (firedAt == null) return 'None yet';
    final late = (status.lastLate ?? Duration.zero).inMilliseconds / 1000;
    return 'Fired at ${clock(firedAt)}, ${late.toStringAsFixed(1)} s late\n'
        '${status.lastResult ?? ''}';
  }
}
