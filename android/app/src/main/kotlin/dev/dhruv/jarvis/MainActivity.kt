package dev.dhruv.jarvis

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.speech.tts.Voice
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Kotlin side of the "jarvis/core" channel. */
class MainActivity : FlutterActivity() {

    private val voices by lazy { VoiceCatalog(this) }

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
                            schedule(delaySeconds, sentences, result)
                        }
                    }
                    "scheduleBackgroundBrief" -> {
                        val delaySeconds = call.argument<Number>("delaySeconds")?.toLong()
                        if (delaySeconds == null) {
                            result.error("bad_args", "delaySeconds is required", null)
                        } else {
                            schedule(delaySeconds, null, result)
                        }
                    }
                    "cancelAlarm" -> {
                        AlarmScheduler.cancel(this)
                        result.success(null)
                    }
                    "getFilesDir" -> result.success(filesDir.path)
                    "playNow" -> {
                        if (JarvisSessionService.state == JarvisSessionService.State.IDLE) {
                            voices.stop()
                            JarvisSessionService.playBrief(this)
                            result.success(null)
                        } else {
                            result.error("busy", "JARVIS is already speaking", null)
                        }
                    }
                    "listVoices" -> voices.list { list ->
                        if (list == null) {
                            result.error("no_speech", "The speech engine didn't start", null)
                        } else {
                            result.success(voiceList(list))
                        }
                    }
                    "tryVoice" -> {
                        if (JarvisSessionService.state == JarvisSessionService.State.IDLE) {
                            voices.tryOut(call.arguments as String) { error ->
                                if (error == null) result.success(null)
                                else result.error("voice_failed", error, null)
                            }
                        } else {
                            result.error("busy", "JARVIS is already speaking", null)
                        }
                    }
                    "chooseVoice" -> {
                        VoiceStore(this).chosen = call.arguments as String?
                        result.success(null)
                    }
                    "openVoiceSettings" -> {
                        startActivity(Intent("com.android.settings.TTS_SETTINGS"))
                        result.success(null)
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

    override fun onDestroy() {
        voices.close()
        super.onDestroy()
    }

    private fun schedule(
        delaySeconds: Long, sentences: List<String>?, result: MethodChannel.Result
    ) = try {
        AlarmScheduler.schedule(this, delaySeconds * 1000, sentences)
        result.success(null)
    } catch (e: SecurityException) {
        result.error("exact_alarm_denied", "Exact alarms are not allowed", null)
    }

    private fun voiceList(list: List<Voice>): Map<String, Any?> = mapOf(
        "chosen" to VoiceStore(this).chosen,
        "voices" to list.map {
            mapOf(
                "name" to it.name,
                "country" to it.locale.displayCountry,
                "british" to VoiceCatalog.isBritish(it),
            )
        },
    )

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
