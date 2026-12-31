import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/core/skill_registry.dart';
import 'package:jarvis/main.dart';
import 'package:jarvis/skills/day/day_briefing_skill.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';
import 'package:jarvis/ui/testing_section.dart';
import 'package:material_ui/material_ui.dart';

class FakeNews implements Skill {
  // Lazy, so it is created inside the test's fake clock.
  late final result = Completer<Script>();
  int calls = 0;

  @override
  String get id => NewsBriefSkill.skillId;

  @override
  String get displayName => 'Fake news';

  @override
  Future<Script> prepare(SkillContext ctx) {
    calls++;
    return result.future;
  }
}

class FakeDay implements Skill {
  FakeDay(this.answer);

  final Object answer;

  @override
  String get id => DayBriefingSkill.skillId;

  @override
  String get displayName => 'Fake day';

  @override
  Future<Script> prepare(SkillContext ctx) async => switch (answer) {
    final Script script => script,
    final error => throw error,
  };
}

class FakeStore extends ScriptStore {
  final saved = <Script>[];
  final savedDays = <Script>[];

  @override
  Future<void> saveDay(Script script) async => savedDays.add(script);

  @override
  Future<void> save(Script script) async => saved.add(script);
}

const script = Script(date: '2026-12-26', generatedAt: '', segments: []);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object?> status;
  late bool denyAlarm;
  late List<Map<String, Object?>> log;
  late FakeNews news;
  late FakeStore store;

  setUp(() {
    calls = [];
    status = {
      'notificationsAllowed': true,
      'exactAlarmsAllowed': true,
      'fullScreenAllowed': true,
      'batteryAllowed': true,
      'voiceChosen': true,
      'setupSeen': true,
      'firstCheck': '09:30',
      'aloudUntil': '10:30',
      'lastCheckAt': '14:00',
      'days': [1, 2, 3, 4, 5, 6, 7],
    };
    denyAlarm = false;
    log = [];
    news = FakeNews();
    store = FakeStore();
    messenger.setMockMethodCallHandler(JarvisChannel.channel, (call) async {
      calls.add(call);
      if (call.method == 'scheduleAlarm' && denyAlarm) {
        throw PlatformException(code: 'denied', message: 'No exact alarms');
      }
      if (call.method == 'getCheckLog') return log;
      if (call.method == 'playNow') status['session'] = 'speaking';
      if (call.method == 'tickSetup') {
        final args = call.arguments as Map;
        status[args['name'] as String] = args['on'];
      }
      if (call.method == 'listVoices') {
        return {'voices': <Object?>[], 'chosen': null};
      }
      if (call.method == 'saveSchedule') {
        final args = call.arguments as Map;
        if (args['firstCheck'] == '04:00') {
          throw PlatformException(code: 'bad', message: 'Choose another time');
        }
        status['firstCheck'] = args['firstCheck'];
        status['days'] = args['days'];
      }
      return call.method == 'getStatus' ? status : null;
    });
  });

  Future<void> tap(WidgetTester tester, String label) async {
    // The screen is longer than the test window.
    await tester.scrollUntilVisible(
      find.text(label),
      100,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      JarvisApp(skills: SkillRegistry([news]), store: store),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
  }

  Future<void> openTesting(WidgetTester tester) async {
    await openSettings(tester);
    await tap(tester, 'Testing');
  }

  /// Types a time into the time picker, which opens as a clock.
  Future<void> chooseTime(
    WidgetTester tester,
    String hour,
    String minute,
  ) async {
    await tap(tester, 'First check');
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, hour);
    await tester.enterText(find.byType(TextField).last, minute);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('the setup opens by itself, but only once', (tester) async {
    status['setupSeen'] = false;
    await open(tester);
    expect(find.text('Phone setup'), findsOneWidget);
    expect(find.text('Done'), findsNWidgets(5));
    await tap(tester, 'Finish');
    expect(find.text('Play now'), findsOneWidget);
    expect(status['setupSeen'], true);

    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text('Play now'), findsOneWidget);
    expect(find.text('Phone setup'), findsNothing);
  });

  for (final (key, title, button, method) in [
    ('notificationsAllowed', 'Notifications', 'Allow', 'requestNotifications'),
    ('exactAlarmsAllowed', 'Exact alarms', 'Allow', 'openExactAlarms'),
    ('fullScreenAllowed', 'Full-screen alarm', 'Allow', 'openFullScreen'),
    ('batteryAllowed', 'Battery', 'Open', 'openBattery'),
    ('voiceChosen', 'Voice', 'Choose', 'listVoices'),
  ]) {
    testWidgets('setup: $title has a button until it is done', (tester) async {
      status.addAll({key: false, 'setupSeen': false});
      await open(tester);
      Finder inRow(String text) => find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.text(text),
      );
      expect(find.text('Done'), findsNWidgets(4));
      expect(find.text('Skip for now'), findsOneWidget);
      await tester.tap(inRow(button));
      await tester.pumpAndSettle();
      expect(calls.map((c) => c.method), contains(method));

      // Coming back to the app checks again.
      if (key == 'voiceChosen') await tester.pageBack();
      status[key] = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(inRow('Done'), findsOneWidget);
      expect(find.text('Finish'), findsOneWidget);
    });
  }

  testWidgets('a skipped setup leaves a warning for what the brief needs', (
    tester,
  ) async {
    const warning = 'The morning brief may not play';
    status.addAll({
      'setupSeen': false,
      'batteryAllowed': false,
      'fullScreenAllowed': false,
    });
    await open(tester);
    await tap(tester, 'Skip for now');
    expect(find.text('Finish the phone setup: battery'), findsOneWidget);
    await tap(tester, warning);
    status['batteryAllowed'] = true;
    await tap(tester, 'Skip for now');
    // The full-screen alarm and the voice are only shown in the setup.
    expect(find.text(warning), findsNothing);
  });

  testWidgets('OnePlus steps are ticked by hand, on a OnePlus only', (
    tester,
  ) async {
    await openSettings(tester);
    await tap(tester, 'Phone setup');
    expect(find.text('OnePlus'), findsNothing);
    status['isOnePlus'] = true;
    await tap(tester, 'Finish');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tap(tester, 'Phone setup');
    await tap(tester, 'Deep optimization or Adaptive battery is off');
    expect(status['onePlusBattery'], true);
    expect(find.text('Skip for now', skipOffstage: false), findsOneWidget);
    await tap(tester, 'JARVIS is locked in Recents');
    expect(find.text('Finish', skipOffstage: false), findsOneWidget);
  });

  testWidgets('home only has the brief, and settings are behind the gear', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.text('First check'), findsOneWidget);
    expect(find.text('Test in 3 minutes'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Play now'), findsOneWidget);
    expect(find.text('First check'), findsNothing);
    expect(find.text('Voice'), findsNothing);
    expect(find.text('Check log'), findsNothing);
  });

  testWidgets('settings show the saved time and days', (tester) async {
    status.addAll({
      'firstCheck': '18:00',
      'aloudUntil': '19:00',
      'lastCheckAt': '22:30',
      'days': [1, 3],
    });
    await open(tester);
    expect(find.text('Mon, Wed at 6:00 PM'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('6:00 PM, India time'), findsOneWidget);
    expect(
      find.text(
        'Reads aloud until 7:00 PM. After that, a notification. '
        'Stops at 10:30 PM.',
      ),
      findsOneWidget,
    );
    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
    expect(chips.map((c) => c.selected), [
      ...[true, false, true, false],
      ...[false, false, false],
    ]);
  });

  testWidgets('the last day cannot be switched off', (tester) async {
    status['days'] = [1, 3];
    await openSettings(tester);
    await tap(tester, 'Mon');
    await tap(tester, 'Wed');
    expect(status['days'], [3]);
    expect(calls.where((c) => c.method == 'saveSchedule'), hasLength(1));
    await tap(tester, 'Tue');
    expect(status['days'], [2, 3]);
  });

  testWidgets('a new time is saved, and a day that played is explained', (
    tester,
  ) async {
    status.addAll({
      'playedToday': true,
      'morningOn': true,
      'nextCheck': DateTime(2026, 12, 31, 7, 5).millisecondsSinceEpoch,
    });
    await openSettings(tester);
    expect(find.textContaining('already played'), findsNothing);
    await chooseTime(tester, '7', '05');
    expect(status['firstCheck'], '07:05');
    expect(status['days'], [1, 2, 3, 4, 5, 6, 7]);
    expect(
      find.text(
        "Today's brief has already played. "
        'The new time starts on Thu 31 Dec.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a time that is refused says why and changes nothing', (
    tester,
  ) async {
    status.addAll({'playedToday': true, 'nextCheck': 0});
    await openSettings(tester);
    await chooseTime(tester, '4', '00');
    expect(find.text('Choose another time'), findsOneWidget);
    expect(find.text('9:30 AM, India time'), findsOneWidget);
    expect(find.textContaining('already played'), findsNothing);
    // The error goes away without the rows below it starting over.
    await chooseTime(tester, '7', '05');
    expect(find.text('Choose another time'), findsNothing);
    expect(find.textContaining('already played'), findsOneWidget);
  });

  testWidgets('test buttons schedule the right delay', (tester) async {
    await openTesting(tester);
    await tap(tester, 'Test in 3 minutes');
    await tap(tester, 'Test in 30 minutes');
    final scheduled = calls.where((c) => c.method == 'scheduleAlarm').toList();
    expect(scheduled.map((c) => c.arguments['delaySeconds']), [180, 1800]);
    expect(scheduled.first.arguments['sentences'], testSentences);
  });

  testWidgets('play now downloads, saves, plays and shows the end', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Play now');
    await tap(tester, 'Play now');
    expect(news.calls, 1);
    expect(find.text("Downloading today's news…"), findsOneWidget);

    news.result.complete(script);
    await tester.pumpAndSettle();
    expect(store.saved, [script]);
    expect(find.text('Playing'), findsOneWidget);
    await tap(tester, 'Play now');
    expect(news.calls, 1);

    status.addAll({'session': 'idle', 'lastBriefResult': 'Finished'});
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Last brief: Finished'), findsOneWidget);
  });

  testWidgets('My day saves and plays its own script', (tester) async {
    await tester.pumpWidget(
      JarvisApp(skills: SkillRegistry([news, FakeDay(script)]), store: store),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'My day');
    expect(store.savedDays, [script]);
    expect(store.saved, isEmpty);
    expect(calls.map((c) => c.method), contains('playDay'));
    expect(calls.map((c) => c.method), isNot(contains('playNow')));
  });

  testWidgets('My day says what is missing', (tester) async {
    const problem = SkillException('Choose your city');
    await tester.pumpWidget(
      JarvisApp(skills: SkillRegistry([news, FakeDay(problem)]), store: store),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'My day');
    expect(find.text('Choose your city'), findsOneWidget);
    expect(calls.map((c) => c.method), isNot(contains('playDay')));
  });

  testWidgets('the calendar is optional: no warning, and still finished', (
    tester,
  ) async {
    status['calendarAllowed'] = false;
    await open(tester);
    expect(find.text('The morning brief may not play'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tap(tester, 'Phone setup');
    expect(find.text('Finish', skipOffstage: false), findsOneWidget);
    await tap(tester, 'Allow');
    expect(calls.map((c) => c.method), contains('requestCalendar'));
  });

  testWidgets('no news means nothing is saved or played', (tester) async {
    await open(tester);
    await tap(tester, 'Play now');
    news.result.completeError(
      const SkillException("Today's news isn't out yet"),
    );
    await tester.pumpAndSettle();
    expect(find.text("Today's news isn't out yet"), findsOneWidget);
    expect(store.saved, isEmpty);
    expect(calls.map((c) => c.method), isNot(contains('playNow')));
  });

  testWidgets('background test sets an alarm 2 minutes ahead', (tester) async {
    await openTesting(tester);
    await tap(tester, 'Test in background');
    final call = calls.singleWhere(
      (c) => c.method == 'scheduleBackgroundBrief',
    );
    expect(call.arguments['delaySeconds'], 120);
  });

  testWidgets('the morning brief can be switched on and off', (tester) async {
    await open(tester);
    await tap(tester, 'Morning brief');
    expect(find.text('Every day at 9:30 AM'), findsOneWidget);

    status['morningOn'] = true;
    status['nextCheck'] = DateTime(2026, 12, 31, 9, 30).millisecondsSinceEpoch;
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text('Thu 31 Dec, 09:30:00'), findsOneWidget);
    await tap(tester, 'Morning brief');
    expect(
      calls.where((c) => c.method == 'setMorningOn').map((c) => c.arguments),
      [true, false],
    );
    // The time and days stay as they are.
    expect(calls.map((c) => c.method), isNot(contains('saveSchedule')));
  });

  testWidgets('the test schedule passes on what to pretend', (tester) async {
    await openTesting(tester);
    await tap(tester, 'Test schedule');
    await tap(tester, "Pretend the news isn't out for 2 checks");
    await tap(tester, 'Start in 2 minutes');
    await tap(tester, "Pretend it's after 10:30");
    await tap(tester, 'Start in 2 minutes');
    expect(
      calls
          .where((c) => c.method == 'startTestSchedule')
          .map((c) => c.arguments),
      [
        {'pretendMissing': 2, 'neverAloud': false},
        {'pretendMissing': 2, 'neverAloud': true},
      ],
    );
    expect(calls.map((c) => c.method), isNot(contains('saveSchedule')));
  });

  testWidgets('the check log shows times and results', (tester) async {
    final planned = DateTime(2026, 12, 30, 9, 30);
    log = [
      {
        'planned': planned.millisecondsSinceEpoch,
        'fired': planned.millisecondsSinceEpoch + 400,
        'played': planned.millisecondsSinceEpoch + 6000,
        'result': 'Read aloud',
        'test': false,
      },
    ];
    await openSettings(tester);
    await tap(tester, 'Check log');
    expect(find.text('Wed 30 Dec, 09:30:00'), findsOneWidget);
    expect(
      find.text('Read aloud\nFired 0.4 s late, played at 09:30:06'),
      findsOneWidget,
    );
  });

  testWidgets('cancel cancels the alarm', (tester) async {
    await openTesting(tester);
    await tap(tester, 'Cancel');
    expect(calls.map((c) => c.method), contains('cancelAlarm'));
  });

  testWidgets('missing notification permission can be requested', (
    tester,
  ) async {
    status['notificationsAllowed'] = false;
    await openTesting(tester);
    await tap(tester, 'Allow');
    expect(find.text('Not allowed'), findsOneWidget);
    expect(calls.map((c) => c.method), contains('requestNotifications'));
  });

  testWidgets('errors are shown', (tester) async {
    denyAlarm = true;
    await openTesting(tester);
    await tap(tester, 'Test in 3 minutes');
    expect(find.text('No exact alarms'), findsOneWidget);
  });

  testWidgets('last alarm shows how late it was', (tester) async {
    status.addAll({
      'lastFiredAt': DateTime(2026, 12, 26, 8, 0, 1).millisecondsSinceEpoch,
      'lastLateMs': 1200,
      'lastResult': 'Finished',
    });
    await openTesting(tester);
    await tester.scrollUntilVisible(
      find.textContaining('08:00:01, 1.2 s late'),
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  });
}
