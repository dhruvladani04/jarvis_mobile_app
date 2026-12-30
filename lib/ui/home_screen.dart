import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../background.dart';
import '../core/jarvis_channel.dart';
import '../core/script_store.dart';
import '../core/skill_registry.dart';
import '../skills/news/news_brief_skill.dart';
import 'clock.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import 'status_loader.dart';

/// Play now and the morning brief. Everything else is in Settings.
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

class _HomeScreenState extends State<HomeScreen> with StatusLoader {
  @override
  JarvisChannel get jarvis => widget.jarvis;

  bool _downloading = false;

  /// Why the last tap on Play now didn't start a brief.
  String? _briefProblem;

  @override
  void initState() {
    super.initState();
    _setupOnce();
  }

  /// The phone setup opens by itself the first time.
  Future<void> _setupOnce() async {
    await firstLoad;
    if (!mounted || (status?.setupSeen ?? true)) return;
    await open(SetupScreen(jarvis: jarvis));
    await run(() => jarvis.tickSetup('setupSeen', true));
  }

  Future<void> _playNow() async {
    if (_downloading || session != SessionState.idle) return;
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
      if (problem == null) await jarvis.playNow();
    } on PlatformException catch (e) {
      problem = e.message ?? e.code;
    }
    // Loaded before the button comes back, so a second tap can't slip in.
    await refresh();
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _briefProblem = problem;
    });
  }

  String get _briefText {
    if (_downloading) return "Downloading today's news…";
    return switch (session) {
      SessionState.preparing => "Getting today's news in the background",
      SessionState.speaking => 'Playing',
      SessionState.paused => 'Paused',
      SessionState.idle =>
        _briefProblem ??
            switch (status?.lastBriefResult) {
              final result? => 'Last brief: $result',
              null => 'Ready',
            },
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('JARVIS'),
      actions: [
        IconButton(
          onPressed: () => open(SettingsScreen(jarvis: jarvis)),
          tooltip: 'Settings',
          icon: const Icon(Icons.settings),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: _downloading || session != SessionState.idle
              ? null
              : _playNow,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Play now'),
        ),
        ListTile(title: const Text('News brief'), subtitle: Text(_briefText)),
        if (status case final status?) ..._morningBrief(status),
        if (status case final status?) ?_setupWarning(status),
        if (error case final error?) ErrorRow(error),
      ],
    ),
  );

  /// Only for what the morning brief can't do without.
  Widget? _setupWarning(JarvisStatus status) {
    final missing = [
      if (!status.notificationsAllowed) 'notifications',
      if (!status.exactAlarmsAllowed) 'exact alarms',
      if (!status.batteryAllowed) 'battery',
    ];
    if (missing.isEmpty) return null;
    return ListTile(
      leading: const Icon(Icons.warning_amber),
      title: const Text('The morning brief may not play'),
      subtitle: Text('Finish the phone setup: ${missing.join(', ')}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(SetupScreen(jarvis: jarvis)),
    );
  }

  List<Widget> _morningBrief(JarvisStatus status) => [
    SwitchListTile(
      title: const Text('Morning brief'),
      subtitle: Text(
        '${status.days.length == 7 ? 'Every day' : status.days.map(dayName).join(', ')}'
        ' at ${amPm(status.firstCheck)}',
      ),
      value: status.morningOn,
      onChanged: (on) => run(() => jarvis.setMorningOn(on)),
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
  ];
}
