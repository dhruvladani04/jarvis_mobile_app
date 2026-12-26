package dev.dhruv.jarvis

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Kotlin side of the "jarvis/core" channel. */
class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jarvis/core")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleAlarm" -> {
                        val delaySeconds = call.argument<Number>("delaySeconds")?.toLong()
                        val sentences = call.argument<List<String>>("sentences")
                        if (delaySeconds == null || sentences.isNullOrEmpty()) {
                            result.error("bad_args", "delaySeconds and sentences are required", null)
                        } else {
                            try {
                                AlarmScheduler.schedule(this, delaySeconds * 1000, sentences)
                                result.success(null)
                            } catch (e: SecurityException) {
                                result.error("exact_alarm_denied", "Exact alarms are not allowed", null)
                            }
                        }
                    }
                    "cancelAlarm" -> {
                        AlarmScheduler.cancel(this)
                        result.success(null)
                    }
                    "getFilesDir" -> result.success(filesDir.path)
                    "playNow" -> {
                        if (JarvisSessionService.state == JarvisSessionService.State.IDLE) {
                            JarvisSessionService.playBrief(this)
                            result.success(null)
                        } else {
                            result.error("busy", "JARVIS is already speaking", null)
                        }
                    }
                    "getStatus" -> result.success(status())
                    "requestNotifications" -> {
                        requestNotifications()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun status(): Map<String, Any?> {
        val record = AlarmRecord(this)
        return mapOf(
            "notificationsAllowed" to
                getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
            "exactAlarmsAllowed" to AlarmScheduler.canSchedule(this),
            "scheduledAt" to record.scheduledAt,
            "lastFiredAt" to record.lastFiredAt,
            "lastLateMs" to record.lastLateMs,
            "lastResult" to record.lastResult,
            "session" to JarvisSessionService.state.name.lowercase(),
            "lastBriefResult" to record.lastBriefResult,
        )
    }

    /** Shows the system dialog, or the settings page once Android stops showing the dialog. */
    private fun requestNotifications() {
        val record = AlarmRecord(this)
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT >= 33 &&
            (!record.askedForNotifications || shouldShowRequestPermissionRationale(permission))
        ) {
            record.askedForNotifications = true
            requestPermissions(arrayOf(permission), 1)
        } else {
            startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            )
        }
    }
}
