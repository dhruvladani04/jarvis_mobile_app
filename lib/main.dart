import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'background.dart';
import 'core/jarvis_channel.dart';
import 'core/script_store.dart';
import 'core/skill_registry.dart';
import 'skills/news/news_brief_skill.dart';
import 'ui/clock.dart';
import 'ui/schedule_section.dart';
import 'ui/voice_picker.dart';

const testSentences = [
  'Dhruv, this is JARVIS. The locked phone test is working.',
  'This is the second sentence, so you have time to reach the pause button.',
  'If you pause now, I will start again from the beginning of this sentence.',
  'That is the end of the test. Have a good day.',
];

void main() => runApp(JarvisApp(skills: SkillRegistry([NewsBriefSkill()])));

class JarvisApp extends StatelessWidget {
  const JarvisApp({
    super.key,
    required this.skills,
    this.store = const ScriptStore(),
  });

  final SkillRegistry skills;
  final ScriptStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'JARVIS',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
    ),
    home: HomeScreen(skills: skills, store: store),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.skills,
    required this.store,
    this.jarvis = const JarvisChannel(),
  });

  final SkillRegistry skills;
  final ScriptStore store;
  final JarvisChannel jarvis;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final AppLifecycleListener _lifecycle;
  JarvisStatus? _status;
  String? _error;
  Timer? _sessionPoll;
  bool _downloading = false;

  /// Why the last tap on Play now didn't start a brief.
  String? _briefProblem;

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
    _sessionPoll?.cancel();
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
    _followSession();
  }

  /// While JARVIS speaks, checks every second so the screen shows when it ends.
  void _followSession() {
    if (_session == SessionState.idle) {
      _sessionPoll?.cancel();
      _sessionPoll = null;
    } else {
      _sessionPoll ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => _refresh(),
      );
    }
  }

  SessionState get _session => _status?.session ?? SessionState.idle;

  Future<void> _playNow() async {
    if (_downloading || _session != SessionState.idle) return;
    setState(() {
      _downloading = true;
      _briefProblem = null;
    });
    String? problem;
    try {
      problem = await saveBrief(
        widget.skills[NewsBriefSkill.skillId],
        widget.store,
      );
      if (problem == null) await widget.jarvis.playNow();
    } on PlatformException catch (e) {
      problem = e.message ?? e.code;
    }
    // Loaded before the button comes back, so a second tap can't slip in.
    await _refresh();
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _briefProblem = problem;
    });
  }

  String get _briefText {
    if (_downloading) return "Downloading today's news…";
    return switch (_session) {
      SessionState.preparing => "Getting today's news in the background",
      SessionState.speaking => 'Playing',
      SessionState.paused => 'Paused',
      SessionState.idle =>
        _briefProblem ??
            switch (_status?.lastBriefResult) {
              final result? => 'Last brief: $result',
              null => 'Ready',
            },
    };
  }

  void _setAlarm(Duration delay) =>
      _run(() => widget.jarvis.scheduleAlarm(delay, testSentences));

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('JARVIS')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: _downloading || _session != SessionState.idle
                ? null
                : _playNow,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Play now'),
          ),
          ListTile(title: const Text('News brief'), subtitle: Text(_briefText)),
          if (status != null)
            ScheduleSection(jarvis: widget.jarvis, status: status, run: _run),
          VoicePicker(jarvis: widget.jarvis),
          const Divider(),
          FilledButton.tonal(
            onPressed: () => _setAlarm(const Duration(minutes: 3)),
            child: const Text('Test in 3 minutes'),
          ),
          FilledButton.tonal(
            onPressed: () => _setAlarm(const Duration(minutes: 30)),
            child: const Text('Test in 30 minutes'),
          ),
          FilledButton.tonal(
            onPressed: () => _run(
              () => widget.jarvis.scheduleBackgroundBrief(
                const Duration(minutes: 2),
              ),
            ),
            child: const Text('Test in background'),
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
