import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/core/skill_registry.dart';
import 'package:jarvis/main.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';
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

class FakeStore extends ScriptStore {
  final saved = <Script>[];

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
    status = {'notificationsAllowed': true, 'exactAlarmsAllowed': true};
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
      return call.method == 'getStatus' ? status : null;
    });
  });

  Future<void> tap(WidgetTester tester, String label) async {
    // The screen is longer than the test window.
    await tester.scrollUntilVisible(
      find.text(label),
      100,
      scrollable: find.byType(Scrollable).first,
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

  testWidgets('test buttons schedule the right delay', (tester) async {
    await open(tester);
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
    await open(tester);
    await tap(tester, 'Test in background');
    final call = calls.singleWhere(
      (c) => c.method == 'scheduleBackgroundBrief',
    );
    expect(call.arguments['delaySeconds'], 120);
  });

  testWidgets('the morning brief can be switched on and off', (tester) async {
    await open(tester);
    await tap(tester, 'Morning brief');
    final save = calls.singleWhere((c) => c.method == 'saveSchedule');
    expect(save.arguments['firstCheck'], '09:30');
    expect(save.arguments['days'], [1, 2, 3, 4, 5, 6, 7]);

    status['morningOn'] = true;
    status['nextCheck'] = DateTime(2026, 12, 31, 9, 30).millisecondsSinceEpoch;
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text('Thu 31 Dec, 09:30:00'), findsOneWidget);
    await tap(tester, 'Morning brief');
    expect(calls.map((c) => c.method), contains('cancelSchedule'));
  });

  testWidgets('the test schedule passes on what to pretend', (tester) async {
    await open(tester);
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
    await open(tester);
    await tap(tester, 'Check log');
    expect(find.text('Wed 30 Dec, 09:30:00'), findsOneWidget);
    expect(
      find.text('Read aloud\nFired 0.4 s late, played at 09:30:06'),
      findsOneWidget,
    );
  });

  testWidgets('cancel cancels the alarm', (tester) async {
    await open(tester);
    await tap(tester, 'Cancel');
    expect(calls.map((c) => c.method), contains('cancelAlarm'));
  });

  testWidgets('missing notification permission can be requested', (
    tester,
  ) async {
    status['notificationsAllowed'] = false;
    await open(tester);
    await tap(tester, 'Allow');
    expect(find.text('Not allowed'), findsOneWidget);
    expect(calls.map((c) => c.method), contains('requestNotifications'));
  });

  testWidgets('errors are shown', (tester) async {
    denyAlarm = true;
    await open(tester);
    await tap(tester, 'Test in 3 minutes');
    expect(find.text('No exact alarms'), findsOneWidget);
  });

  testWidgets('last alarm shows how late it was', (tester) async {
    status.addAll({
      'lastFiredAt': DateTime(2026, 12, 26, 8, 0, 1).millisecondsSinceEpoch,
      'lastLateMs': 1200,
      'lastResult': 'Finished',
    });
    await open(tester);
    await tester.scrollUntilVisible(
      find.textContaining('08:00:01, 1.2 s late'),
      200,
    );
  });
}
