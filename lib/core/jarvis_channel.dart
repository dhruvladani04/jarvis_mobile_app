import 'package:flutter/services.dart';

enum SessionState { idle, preparing, speaking, paused }

/// What the Kotlin side knows about permissions, the alarm and the session.
class JarvisStatus {
  const JarvisStatus({
    required this.notificationsAllowed,
    required this.exactAlarmsAllowed,
    this.scheduledAt,
    this.lastFiredAt,
    this.lastLate,
    this.lastResult,
    this.session = SessionState.idle,
    this.lastBriefResult,
  });

  factory JarvisStatus.fromMap(Map<String, Object?> map) {
    DateTime? time(String key) => switch (map[key]) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    };
    return JarvisStatus(
      notificationsAllowed: map['notificationsAllowed'] == true,
      exactAlarmsAllowed: map['exactAlarmsAllowed'] == true,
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
    );
  }

  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
  final DateTime? scheduledAt;
  final DateTime? lastFiredAt;
  final Duration? lastLate;
  final String? lastResult;
  final SessionState session;
  final String? lastBriefResult;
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

  /// Tells the waiting service that the background brief is saved.
  Future<void> briefReady() => channel.invokeMethod('briefReady');

  /// Tells the waiting service why there is no background brief.
  Future<void> briefFailed(String problem) =>
      channel.invokeMethod('briefFailed', problem);

  /// Reads the saved script aloud.
  Future<void> playNow() => channel.invokeMethod('playNow');

  Future<void> requestNotifications() =>
      channel.invokeMethod('requestNotifications');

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
