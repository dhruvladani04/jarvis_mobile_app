import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/jarvis_channel.dart';
import 'clock.dart';

/// The morning brief switch, its log, and the fast test schedule.
class ScheduleSection extends StatefulWidget {
  const ScheduleSection({
    super.key,
    required this.jarvis,
    required this.status,
    required this.run,
  });

  static const firstCheck = '09:30';
  static const everyDay = [1, 2, 3, 4, 5, 6, 7];

  final JarvisChannel jarvis;
  final JarvisStatus status;

  /// Runs a channel call, then reloads the status and shows any error.
  final Future<void> Function(Future<void> Function() action) run;

  @override
  State<ScheduleSection> createState() => _ScheduleSectionState();
}

class _ScheduleSectionState extends State<ScheduleSection> {
  bool _pretendMissing = false;
  bool _neverAloud = false;
  bool _logOpen = false;
  List<CheckEntry>? _log;

  @override
  void didUpdateWidget(ScheduleSection old) {
    super.didUpdateWidget(old);
    // The status was reloaded, so the log may have changed too.
    if (_logOpen && old.status != widget.status) _loadLog();
  }

  Future<void> _loadLog() async {
    List<CheckEntry>? log;
    try {
      log = await widget.jarvis.getCheckLog();
    } on PlatformException {
      log = null;
    }
    if (mounted) setState(() => _log = log);
  }

  @override
  Widget build(BuildContext context) {
    final JarvisChannel jarvis = widget.jarvis;
    final status = widget.status;
    return Column(
      children: [
        SwitchListTile(
          title: const Text('Morning brief'),
          subtitle: const Text('Every day at 9:30 AM'),
          value: status.morningOn,
          onChanged: (on) => widget.run(
            on
                ? () => jarvis.saveSchedule(
                    ScheduleSection.firstCheck,
                    ScheduleSection.everyDay,
                  )
                : jarvis.cancelSchedule,
          ),
        ),
        ListTile(
          title: const Text('Next check'),
          subtitle: Text(switch (status.nextCheck) {
            final next? => dayAndClock(next),
            null => 'Not set',
          }),
        ),
        ListTile(
          title: const Text('Last check'),
          subtitle: Text(status.lastCheckResult ?? 'None yet'),
        ),
        ExpansionTile(
          title: const Text('Check log'),
          subtitle: const Text('Last 14 days'),
          onExpansionChanged: (open) {
            _logOpen = open;
            if (open) _loadLog();
          },
          children: [
            if (_log?.isEmpty ?? true)
              const ListTile(title: Text('Nothing yet'))
            else
              for (final entry in _log!) _logRow(entry),
          ],
        ),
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
      ],
    );
  }

  static Widget _logRow(CheckEntry entry) {
    final late = entry.fired.difference(entry.planned).inMilliseconds / 1000;
    final played = entry.played;
    return ListTile(
      title: Text(
        '${dayAndClock(entry.planned)}${entry.isTest ? ' (test)' : ''}',
      ),
      subtitle: Text(
        '${entry.result}\n'
        'Fired ${late.toStringAsFixed(1)} s late'
        '${played == null ? '' : ', played at ${clock(played)}'}',
      ),
    );
  }
}
