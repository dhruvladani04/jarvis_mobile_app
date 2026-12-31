import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../background.dart';
import '../core/ask_jarvis.dart';
import '../core/assistant.dart';
import '../core/command_rules.dart';
import '../core/gemini_client.dart';
import '../core/jarvis_channel.dart';
import '../core/microphone.dart';
import '../core/script_store.dart';
import '../core/skill_registry.dart';
import '../skills/day/day_briefing_skill.dart';
import '../skills/news/news_brief_skill.dart';
import '../core/clock.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import 'status_loader.dart';
import 'talk_section.dart';

/// Play now, My day, talking to JARVIS and the morning brief. Everything else is in Settings.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.skills,
    required this.store,
    this.jarvis = const JarvisChannel(),
    this.microphone,
    this.gemini,
  });

  final SkillRegistry skills;
  final ScriptStore store;
  final JarvisChannel jarvis;

  /// Only given in tests.
  final Microphone? microphone;
  final GeminiClient? gemini;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with StatusLoader {
  @override
  JarvisChannel get jarvis => widget.jarvis;

  late final _microphone = widget.microphone ?? Microphone();
  late final _assistant = Assistant(
    jarvis: jarvis,
    playNews: () async {
      // The brief has just been stopped, and the buttons don't know yet.
      await refresh();
      await _playNow();
    },
    playDay: () => _playDay(inBetween: true),
    questions: AskJarvis(
      jarvis: jarvis,
      store: widget.store,
      gemini: widget.gemini,
    ),
  );

  /// What is being prepared, in words for the screen.
  String? _preparing;

  /// Why the last tap on Play now or My day didn't start anything.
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

  Future<void> _playNow() => _start(
    "Downloading today's news…",
    () => saveBrief(widget.skills[NewsBriefSkill.skillId], widget.store),
    jarvis.playNow,
  );

  Future<void> _playDay({bool inBetween = false}) => _start(
    'Looking at your day…',
    () => prepareAndSave(
      widget.skills[DayBriefingSkill.skillId],
      widget.store.saveDay,
    ),
    jarvis.playDay,
    inBetween: inBetween,
  );

  /// Has a script written and played. [prepare] gives null or what went wrong.
  /// With [inBetween], a brief that is being read waits for it.
  Future<void> _start(
    String preparing,
    Future<String?> Function() prepare,
    Future<void> Function() play, {
    bool inBetween = false,
  }) async {
    if (inBetween ? _preparing != null : _busy) return;
    setState(() {
      _preparing = preparing;
      _briefProblem = null;
    });
    String? problem;
    try {
      problem = await prepare();
      if (problem == null) await play();
    } on PlatformException catch (e) {
      problem = e.message ?? e.code;
    }
    // Loaded before the button comes back, so a second tap can't slip in.
    await refresh();
    if (!mounted) return;
    setState(() {
      _preparing = null;
      _briefProblem = problem;
    });
  }

  bool get _busy => _preparing != null || session != SessionState.idle;

  String get _briefText {
    if (_preparing case final preparing?) return preparing;
    return switch (session) {
      SessionState.preparing => "Getting today's news in the background",
      SessionState.speaking when status!.answering => 'Answering',
      SessionState.speaking => 'Playing$_place',
      SessionState.paused => 'Paused$_place',
      SessionState.idle =>
        _briefProblem ??
            switch (status?.lastBriefResult) {
              final result? => 'Last brief: $result',
              null => 'Ready',
            },
    };
  }

  /// Like ': AI & Tech, story 2'
  String get _place {
    final section = status?.section;
    if (section == null) return '';
    final story = status?.story;
    return ': $section${story == null ? '' : ', story $story'}';
  }

  /// Pause or Continue, while something is being read.
  Widget? get _toggle {
    final paused = session == SessionState.paused;
    if (!paused && session != SessionState.speaking) return null;
    return OutlinedButton.icon(
      onPressed: () => run(
        () => jarvis.control(
          Command(paused ? CommandKind.resume : CommandKind.pause),
        ),
      ),
      icon: Icon(paused ? Icons.play_arrow : Icons.pause),
      label: Text(paused ? 'Continue' : 'Pause'),
    );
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
          onPressed: _busy ? null : _playNow,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Play now'),
        ),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _playDay,
          icon: const Icon(Icons.wb_sunny_outlined),
          label: const Text('My day'),
        ),
        ListTile(title: const Text('News brief'), subtitle: Text(_briefText)),
        ?_toggle,
        TalkSection(
          // Keeps the answer when the button above comes or goes.
          key: const ValueKey('talk'),
          assistant: _assistant,
          microphone: _microphone,
          onChanged: refresh,
          canTellMore: _toggle != null && status?.lastStory != null,
        ),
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
