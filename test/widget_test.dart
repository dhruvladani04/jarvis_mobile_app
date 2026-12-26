import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis/core/jarvis_channel.dart';
import 'package:jarvis/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object?> status;
  late bool denyAlarm;

  setUp(() {
    calls = [];
    status = {'notificationsAllowed': true, 'exactAlarmsAllowed': true};
    denyAlarm = false;
    messenger.setMockMethodCallHandler(JarvisChannel.channel, (call) async {
      calls.add(call);
      if (call.method == 'scheduleAlarm' && denyAlarm) {
        throw PlatformException(code: 'denied', message: 'No exact alarms');
      }
      return call.method == 'getStatus' ? status : null;
    });
  });

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const JarvisApp());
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
    expect(find.textContaining('08:00:01, 1.2 s late'), findsOneWidget);
  });
}
