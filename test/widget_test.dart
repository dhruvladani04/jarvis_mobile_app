import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/core/script_store.dart';
import 'package:jarvis/core/skill.dart';
import 'package:jarvis/core/skill_registry.dart';
import 'package:jarvis/main.dart';
import 'package:jarvis/skills/news/news_brief_skill.dart';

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
  late FakeNews news;
  late FakeStore store;

  setUp(() {
    calls = [];
    status = {'notificationsAllowed': true, 'exactAlarmsAllowed': true};
    denyAlarm = false;
    news = FakeNews();
    store = FakeStore();
    messenger.setMockMethodCallHandler(JarvisChannel.channel, (call) async {
      calls.add(call);
      if (call.method == 'scheduleAlarm' && denyAlarm) {
        throw PlatformException(code: 'denied', message: 'No exact alarms');
      }
      if (call.method == 'playNow') status['session'] = 'speaking';
      return call.method == 'getStatus' ? status : null;
    });
  });

  Future<void> tap(WidgetTester tester, String label) async {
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
    expect(find.text('Not allowed'), findsOneWidget);
    await tap(tester, 'Allow');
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
