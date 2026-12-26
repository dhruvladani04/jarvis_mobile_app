import 'package:flutter/services.dart';

/// What the Kotlin side knows about permissions and the alarm.
class JarvisStatus {
  const JarvisStatus({
    required this.notificationsAllowed,
    required this.exactAlarmsAllowed,
    this.scheduledAt,
    this.lastFiredAt,
    this.lastLate,
    this.lastResult,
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
    );
  }

  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
  final DateTime? scheduledAt;
  final DateTime? lastFiredAt;
  final Duration? lastLate;
  final String? lastResult;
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

  Future<void> requestNotifications() =>
      channel.invokeMethod('requestNotifications');

  Future<JarvisStatus> getStatus() async => JarvisStatus.fromMap(
    await channel.invokeMapMethod<String, Object?>('getStatus') ?? {},
  );
}
