import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/command_rules.dart';
import 'package:jarvis/core/gemini_client.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/microphone.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/core/skill_registry.dart';
import 'package:jarvis/skills/day/day_briefing_skill.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';
import 'package:jarvis/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class FakeMicrophone extends Microphone {
  Completer<String>? heard;
  int cancelled = 0;

  @override
  Future<String> listen({void Function(String words)? onPartial}) {
    onPartial?.call('skip…');
    return (heard = Completer<String>()).future;
  }

  @override
  Future<void> cancel() async {
    cancelled++;
    if (heard case final heard? when !heard.isCompleted) {
      heard.completeError(const MicrophoneException('Cancelled'));
    }
  }
}

class FakeSkill implements Skill {
  const FakeSkill(this.id);

  @override
  final String id;

  @override
  String get displayName => id;

  @override
  Future<Script> prepare(SkillContext ctx) async =>
      const Script(date: '', generatedAt: '', segments: []);
}

/// Always wants the brief at 8:00.
class FakeGemini extends GeminiClient {
  @override
  Future<GeminiReply> generate({
    required String key,
    required String instructions,
    required List<Map<String, Object>> contents,
    bool readPages = false,
    Map<String, Object>? schema,
    Duration spent = Duration.zero,
  }) async => (
    text: '{"action": "set_schedule", "time": "08:00"}',
    triedPage: false,
    readPage: false,
  );
}

class FakeStore extends ScriptStore {
  @override
  Future<void> save(Script script) async {}

  @override
  Future<void> saveDay(Script script) async {}

  @override
  Future<({String date, List<StoryDetails> stories})?> savedStories() async =>
      null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late String session;
  late List<String> done;
  late FakeMicrophone microphone;
  String? key;

  setUp(() {
    key = null;
    session = 'speaking';
    done = [];
    microphone = FakeMicrophone();
    messenger.setMockMethodCallHandler(JarvisChannel.channel, (call) async {
      switch (call.method) {
        case 'getStatus':
          return {
            'setupSeen': true,
            'notificationsAllowed': true,
            'exactAlarmsAllowed': true,
            'batteryAllowed': true,
            'firstCheck': '09:30',
            'aloudUntil': '10:30',
            'lastCheckAt': '14:00',
            'days': [1, 2, 3, 4, 5, 6, 7],
            'session': session,
            if (session != 'idle') ...{
              'section': 'AI & Tech',
              'story': 2,
              'lastStory': 2,
              'sections': ['AI & Tech', 'Finance & Markets', 'My day'],
            },
          };
        case 'control':
          if (session == 'idle') return false;
          final args = call.arguments as Map;
          done.add([args['command'], ?args['section']].join(' '));
          session = switch (args['command']) {
            'pause' => 'paused',
            'stop' => 'idle',
            _ => 'speaking',
          };
          return true;
        case 'getGeminiKey':
          return key;
        case 'previewSchedule':
          return DateTime.now().millisecondsSinceEpoch;
        case 'saveSchedule':
          done.add('${call.arguments}');
        case 'getFilesDir':
          return 'there/is/no/such/folder';
        case 'playNow' || 'playDay' || 'say':
          done.add(call.method);
          session = 'speaking';
      }
      return null;
    });
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          skills: SkillRegistry([
            const FakeSkill(NewsBriefSkill.skillId),
            const FakeSkill(DayBriefingSkill.skillId),
          ]),
          store: FakeStore(),
          microphone: microphone,
          gemini: FakeGemini(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
  }

  Future<void> tapTalk(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Talk'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows what is being read, with a button to pause', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Playing: AI & Tech, story 2'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Paused: AI & Tech, story 2'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(done, ['pause', 'resume']);
    session = 'idle';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('a typed command pauses first, then acts', (tester) async {
    await open(tester);
    await type(tester, 'Next');
    await type(tester, 'skip to finance');
    expect(done, ['pause', 'next', 'pause', 'skipTo Finance & Markets']);
    expect(find.text('“skip to finance”'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'skip to finance'), findsNothing);
  });

  testWidgets('the button to hear more is there while a brief is open', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Tell me more'));
    await tester.pumpAndSettle();
    expect(done, ['pause', 'say']);
    expect(find.textContaining('I have no stories yet'), findsOneWidget);
    session = 'idle';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Tell me more'), findsNothing);
  });

  testWidgets('a new time is only saved after a tap on yes', (tester) async {
    key = 'key';
    await open(tester);
    expect(find.text('Yes'), findsNothing);
    await type(tester, 'start at 8 tomorrow');
    expect(
      find.textContaining(
        'Every day at 8:00 AM, starting today. Should I save it?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.text('Yes'), findsNothing);
    expect(done.where((d) => d.contains('08:00')), isEmpty);

    await type(tester, 'start at 8 tomorrow');
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(done.where((d) => d.contains('08:00')), [
      '{firstCheck: 08:00, days: [1, 2, 3, 4, 5, 6, 7]}',
    ]);
    expect(find.text('Yes'), findsNothing);
  });

  testWidgets('the microphone pauses, listens once and does the same', (
    tester,
  ) async {
    await open(tester);
    expect(microphone.heard, isNull);
    await tapTalk(tester);
    expect(done, ['pause']);
    expect(find.text('skip…'), findsOneWidget);
    microphone.heard!.complete('skip to finance');
    await tester.pumpAndSettle();
    expect(done.skip(1), ['pause', 'skipTo Finance & Markets']);
    expect(find.byTooltip('Talk'), findsOneWidget);
  });

  testWidgets('without a microphone it says so, and typing still works', (
    tester,
  ) async {
    await open(tester);
    await tapTalk(tester);
    microphone.heard!.completeError(
      const MicrophoneException('This phone has no speech recognition.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('This phone has no speech recognition.'), findsOneWidget);
    // It stays paused until you go on.
    expect(done, ['pause']);
    expect(find.text('Continue'), findsOneWidget);
    await type(tester, 'continue');
    expect(done.last, 'resume');
  });

  testWidgets('it stops listening when the app leaves the screen', (
    tester,
  ) async {
    await open(tester);
    await tapTalk(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(microphone.cancelled, isPositive);
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsOneWidget);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  });

  testWidgets('my day goes in between, and the news replaces the brief', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'my day');
    expect(done, ['pause', 'playDay']);
    await type(tester, 'what do I have tomorrow?');
    expect(done.skip(2), ['pause', 'playDay']);
    expect(find.textContaining('I can only look at today'), findsOneWidget);
    await type(tester, 'play the news');
    expect(done.skip(4), ['pause', 'stop', 'playNow']);
  });

  testWidgets('says when nothing is being read, or there is no key', (
    tester,
  ) async {
    session = 'idle';
    await open(tester);
    await type(tester, 'repeat');
    expect(
      find.textContaining('Nothing is being read right now.'),
      findsOneWidget,
    );
    await type(tester, 'blah');
    expect(find.textContaining('I need a Gemini key'), findsOneWidget);
    await type(tester, 'play the news');
    expect(done, ['say', 'pause', 'stop', 'playNow']);
  });

  test('every command has the name Kotlin knows', () {
    expect(CommandKind.values.map((k) => k.name).take(6), [
      ...['next', 'repeat', 'pause', 'resume', 'stop', 'skipTo'],
    ]);
  });
}
