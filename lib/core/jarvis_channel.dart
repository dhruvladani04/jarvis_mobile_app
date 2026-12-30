import 'package:flutter/services.dart';

enum SessionState { idle, preparing, speaking, paused }

/// What the Kotlin side knows about permissions, the alarm and the session.
class JarvisStatus {
  const JarvisStatus({
    required this.notificationsAllowed,
    required this.exactAlarmsAllowed,
    required this.fullScreenAllowed,
    required this.batteryAllowed,
    required this.voiceChosen,
    this.isOnePlus = false,
    this.onePlusBattery = false,
    this.onePlusRecents = false,
    this.setupSeen = false,
    this.scheduledAt,
    this.lastFiredAt,
    this.lastLate,
    this.lastResult,
    this.session = SessionState.idle,
    this.lastBriefResult,
    this.morningOn = false,
    required this.firstCheck,
    required this.aloudUntil,
    required this.lastCheckAt,
    required this.days,
    this.playedToday = false,
    this.nextCheck,
    this.lastCheckResult,
    this.testOn = false,
    this.nextTestCheck,
  });

  factory JarvisStatus.fromMap(Map<String, Object?> map) {
    DateTime? time(String key) => switch (map[key]) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    };
    return JarvisStatus(
      notificationsAllowed: map['notificationsAllowed'] == true,
      exactAlarmsAllowed: map['exactAlarmsAllowed'] == true,
      fullScreenAllowed: map['fullScreenAllowed'] == true,
      batteryAllowed: map['batteryAllowed'] == true,
      voiceChosen: map['voiceChosen'] == true,
      isOnePlus: map['isOnePlus'] == true,
      onePlusBattery: map['onePlusBattery'] == true,
      onePlusRecents: map['onePlusRecents'] == true,
      setupSeen: map['setupSeen'] == true,
      scheduledAt: time('scheduledAt'),
      lastFiredAt: time('lastFiredAt'),
      lastLate: switch (map['lastLateMs']) {
        final int ms => Duration(milliseconds: ms),
        _ => null,
      },
      lastResult: map['lastResult'] as String?,
      session:
          SessionState.values.asNameMap()[map['session']] ?? SessionState.idle,
      lastBriefResult: map['lastBriefResult'] as String?,
      morningOn: map['morningOn'] == true,
      firstCheck: map['firstCheck']! as String,
      aloudUntil: map['aloudUntil']! as String,
      lastCheckAt: map['lastCheckAt']! as String,
      days: (map['days']! as List).cast<int>(),
      playedToday: map['playedToday'] == true,
      nextCheck: time('nextCheck'),
      lastCheckResult: map['lastCheckResult'] as String?,
      testOn: map['testOn'] == true,
      nextTestCheck: time('nextTestCheck'),
    );
  }

  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
  final bool fullScreenAllowed;

  /// Android's battery optimization doesn't hold JARVIS back.
  final bool batteryAllowed;
  final bool voiceChosen;
  final bool isOnePlus;

  /// Steps that only the user can check, so they tick them.
  final bool onePlusBattery;
  final bool onePlusRecents;
  final bool setupSeen;
  final DateTime? scheduledAt;
  final DateTime? lastFiredAt;
  final Duration? lastLate;
  final String? lastResult;
  final SessionState session;
  final String? lastBriefResult;
  final bool morningOn;

  /// The morning schedule in India time, like '09:30'.
  final String firstCheck;
  final String aloudUntil;
  final String lastCheckAt;

  /// Weekdays from 1 (Monday) to 7.
  final List<int> days;

  /// Today's brief was played or announced, so there are no more checks today.
  final bool playedToday;
  final DateTime? nextCheck;
  final String? lastCheckResult;
  final bool testOn;
  final DateTime? nextTestCheck;
}

/// One check of the morning schedule or the test schedule.
class CheckEntry {
  const CheckEntry({
    required this.planned,
    required this.fired,
    required this.result,
    required this.isTest,
    this.played,
  });

  factory CheckEntry.fromMap(Map<Object?, Object?> map) {
    DateTime time(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms! as int);
    return CheckEntry(
      planned: time(map['planned']),
      fired: time(map['fired']),
      result: map['result']! as String,
      isTest: map['test']! as bool,
      played: map['played'] == null ? null : time(map['played']),
    );
  }

  final DateTime planned;
  final DateTime fired;
  final String result;
  final bool isTest;

  /// When the brief started playing, if it did.
  final DateTime? played;
}

/// An English voice that works offline.
class JarvisVoice {
  const JarvisVoice({
    required this.name,
    required this.country,
    required this.british,
  });

  final String name;
  final String country;
  final bool british;
}

/// Dart side of the "jarvis/core" channel.
class JarvisChannel {
  const JarvisChannel();

  static const channel = MethodChannel('jarvis/core');

  Future<void> scheduleAlarm(Duration delay, List<String> sentences) =>
      channel.invokeMethod('scheduleAlarm', {
        'delaySeconds': delay.inSeconds,
        'sentences': sentences,
      });

  /// Sets an alarm that gets the news and reads it with the app closed.
  Future<void> scheduleBackgroundBrief(Duration delay) => channel.invokeMethod(
    'scheduleBackgroundBrief',
    {'delaySeconds': delay.inSeconds},
  );

  Future<void> cancelAlarm() => channel.invokeMethod('cancelAlarm');

  /// The app's private folder, as Kotlin sees it.
  Future<String> getFilesDir() async =>
      (await channel.invokeMethod<String>('getFilesDir'))!;

  /// Saves the morning schedule, and moves the next check if it's on.
  /// [firstCheck] is India time, like '09:30', and [days] are weekdays from 1
  /// (Monday) to 7.
  Future<void> saveSchedule(String firstCheck, List<int> days) => channel
      .invokeMethod('saveSchedule', {'firstCheck': firstCheck, 'days': days});

  Future<void> setMorningOn(bool on) =>
      channel.invokeMethod('setMorningOn', on);

  /// Starts a separate, fast schedule: first check in 2 minutes, then every
  /// minute.
  Future<void> startTestSchedule({
    required int pretendMissing,
    required bool neverAloud,
  }) => channel.invokeMethod('startTestSchedule', {
    'pretendMissing': pretendMissing,
    'neverAloud': neverAloud,
  });

  Future<void> stopTestSchedule() => channel.invokeMethod('stopTestSchedule');

  /// The checks of the last 14 days, newest first.
  Future<List<CheckEntry>> getCheckLog() async => [
    for (final entry in (await channel.invokeListMethod<Map>('getCheckLog'))!)
      CheckEntry.fromMap(entry),
  ];

  /// Tells the waiting service that the background brief is saved.
  Future<void> briefReady() => channel.invokeMethod('briefReady');

  /// Tells the waiting service why there is no background brief.
  Future<void> briefFailed(String problem) =>
      channel.invokeMethod('briefFailed', problem);

  /// Reads the saved script aloud.
  Future<void> playNow() => channel.invokeMethod('playNow');

  Future<void> requestNotifications() =>
      channel.invokeMethod('requestNotifications');

  Future<void> openExactAlarms() => channel.invokeMethod('openExactAlarms');

  Future<void> openFullScreen() => channel.invokeMethod('openFullScreen');

  Future<void> openBattery() => channel.invokeMethod('openBattery');

  /// Remembers [name], which is one of 'setupSeen', 'onePlusBattery' and
  /// 'onePlusRecents'.
  Future<void> tickSetup(String name, bool on) =>
      channel.invokeMethod('tickSetup', {'name': name, 'on': on});

  /// The offline English voices, British ones first, and the name of the chosen
  /// one (null for the phone's default voice).
  Future<({List<JarvisVoice> voices, String? chosen})> listVoices() async {
    final map = (await channel.invokeMapMethod<String, Object?>('listVoices'))!;
    return (
      voices: [
        for (final voice in (map['voices']! as List).cast<Map>())
          JarvisVoice(
            name: voice['name'] as String,
            country: voice['country'] as String,
            british: voice['british'] as bool,
          ),
      ],
      chosen: map['chosen'] as String?,
    );
  }

  /// Says a sample sentence, and completes when it's over.
  Future<void> tryVoice(String name) => channel.invokeMethod('tryVoice', name);

  /// Uses this voice everywhere. Null means the phone's default voice.
  Future<void> chooseVoice(String? name) =>
      channel.invokeMethod('chooseVoice', name);

  Future<void> openVoiceSettings() => channel.invokeMethod('openVoiceSettings');

  Future<JarvisStatus> getStatus() async => JarvisStatus.fromMap(
    await channel.invokeMapMethod<String, Object?>('getStatus') ?? {},
  );
}
