import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/jarvis_channel.dart';

const testSentences = [
  'Dhruv, this is JARVIS. The locked phone test is working.',
  'This is the second sentence, so you have time to reach the pause button.',
  'If you pause now, I will start again from the beginning of this sentence.',
  'That is the end of the test. Have a good day.',
];

void main() => runApp(const JarvisApp());

class JarvisApp extends StatelessWidget {
  const JarvisApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'JARVIS',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
    ),
    home: const AlarmTestScreen(),
  );
}

class AlarmTestScreen extends StatefulWidget {
  const AlarmTestScreen({super.key, this.jarvis = const JarvisChannel()});

  final JarvisChannel jarvis;

  @override
  State<AlarmTestScreen> createState() => _AlarmTestScreenState();
}

class _AlarmTestScreenState extends State<AlarmTestScreen> {
  late final AppLifecycleListener _lifecycle;
  JarvisStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Coming back from a permission dialog or the lock screen can change the status.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() => _run(() async {});

  /// Runs a channel call, then reloads the status and shows any error on screen.
  Future<void> _run(Future<void> Function() action) async {
    String? error;
    JarvisStatus? status;
    try {
      await action();
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    }
    try {
      status = await widget.jarvis.getStatus();
    } on PlatformException catch (e) {
      error ??= e.message ?? e.code;
    }
    if (!mounted) return;
    setState(() {
      _status = status ?? _status;
      _error = error;
    });
  }

  void _setAlarm(Duration delay) =>
      _run(() => widget.jarvis.scheduleAlarm(delay, testSentences));

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('JARVIS alarm test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton(
            onPressed: () => _setAlarm(const Duration(minutes: 3)),
            child: const Text('Test in 3 minutes'),
          ),
          FilledButton.tonal(
            onPressed: () => _setAlarm(const Duration(minutes: 30)),
            child: const Text('Test in 30 minutes'),
          ),
          OutlinedButton(
            onPressed: () => _run(widget.jarvis.cancelAlarm),
            child: const Text('Cancel'),
          ),
          if (_error case final error?)
            ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(error),
              textColor: Theme.of(context).colorScheme.error,
            ),
          if (status != null) ...[
            const Divider(),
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
                      onPressed: () => _run(widget.jarvis.requestNotifications),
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
                onPressed: _refresh,
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _allowed(bool allowed) => allowed ? 'Allowed' : 'Not allowed';

  static String _alarmText(DateTime? at) {
    if (at == null) return 'Not set';
    final overdue = DateTime.now().difference(at) > const Duration(minutes: 1);
    return overdue
        ? 'Was set for ${_clock(at)} but has not fired'
        : 'Set for ${_clock(at)}';
  }

  static String _lastText(JarvisStatus status) {
    final firedAt = status.lastFiredAt;
    if (firedAt == null) return 'None yet';
    final late = (status.lastLate ?? Duration.zero).inMilliseconds / 1000;
    return 'Fired at ${_clock(firedAt)}, ${late.toStringAsFixed(1)} s late\n'
        '${status.lastResult ?? ''}';
  }

  static String _clock(DateTime t) =>
      [t.hour, t.minute, t.second].map((n) => '$n'.padLeft(2, '0')).join(':');
}
