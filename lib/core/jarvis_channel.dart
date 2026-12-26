import 'package:flutter/services.dart';

enum SessionState { idle, speaking, paused }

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

/// Dart side of the "jarvis/core" channel.
class JarvisChannel {
  const JarvisChannel();

  static const channel = MethodChannel('jarvis/core');

  Future<void> scheduleAlarm(Duration delay, List<String> sentences) =>
      channel.invokeMethod('scheduleAlarm', {
        'delaySeconds': delay.inSeconds,
        'sentences': sentences,
      });

  Future<void> cancelAlarm() => channel.invokeMethod('cancelAlarm');

  /// The app's private folder, as Kotlin sees it.
  Future<String> getFilesDir() async =>
      (await channel.invokeMethod<String>('getFilesDir'))!;

  /// Reads the saved script aloud.
  Future<void> playNow() => channel.invokeMethod('playNow');

  Future<void> requestNotifications() =>
      channel.invokeMethod('requestNotifications');

  Future<JarvisStatus> getStatus() async => JarvisStatus.fromMap(
    await channel.invokeMapMethod<String, Object?>('getStatus') ?? {},
  );
}
