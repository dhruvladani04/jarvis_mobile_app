package dev.dhruv.jarvis

import android.content.Intent
import android.os.Bundle
import android.speech.tts.Voice
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.GeneralSecurityException
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalTime

/** Kotlin side of the "jarvis/core" channel. */
class MainActivity : FlutterActivity() {

    private val voices by lazy { VoiceCatalog(this) }
    private val setup by lazy { PhoneSetup(this) }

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
                    "previewSchedule", "saveSchedule" -> {
                        val schedule = BriefSchedule(
                            LocalTime.parse(call.argument<String>("firstCheck")),
                            call.argument<List<Int>>("days")!!.map(DayOfWeek::of).toSet()
                        )
                        val problem = schedule.problem
                        val store = ScheduleStore.morning(this)
                        if (problem != null) {
                            result.error("bad_schedule", problem, null)
                        } else if (call.method == "previewSchedule") {
                            result.success(store.preview(schedule)?.toEpochMilli())
                        } else {
                            ifAllowed(result) { store.schedule = schedule }
                        }
                    }
                    "setMorningOn" -> ifAllowed(result) {
                        ScheduleStore.morning(this).run {
                            if (call.arguments as Boolean) turnOn() else turnOff()
                        }
                    }
                    "startTestSchedule" -> ifAllowed(result) {
                        ScheduleStore.test(this).startTest(
                            pretendMissing = call.argument<Int>("pretendMissing")!!,
                            neverAloud = call.argument<Boolean>("neverAloud")!!
                        )
                    }
                    "stopTestSchedule" -> {
                        ScheduleStore.test(this).turnOff()
                        result.success(null)
                    }
                    "getCheckLog" -> result.success(CheckLog(this).entries())
                    "cancelAlarm" -> {
                        AlarmScheduler.cancel(this)
                        result.success(null)
                    }
                    "getFilesDir" -> result.success(filesDir.path)
                    "playDay" -> speakUp(result) { JarvisSessionService.playDay(this) }
                    "say" -> speakUp(result) {
                        JarvisSessionService.say(this, call.arguments<List<String>>()!!)
                    }
                    "getGeminiKey" -> result.success(GeminiKeyStore(this).read())
                    "saveGeminiKey" -> try {
                        GeminiKeyStore(this).save(call.arguments<String>()!!)
                        result.success(null)
                    } catch (e: GeneralSecurityException) {
                        result.error("not_saved", "This phone couldn't encrypt the key.", null)
                    }
                    "removeGeminiKey" -> {
                        GeminiKeyStore(this).remove()
                        result.success(null)
                    }
                    "playNow" -> {
                        if (JarvisSessionService.state == JarvisSessionService.State.IDLE) {
                            voices.stop()
                            JarvisSessionService.playBrief(this)
                            result.success(null)
                        } else {
                            result.error("busy", "JARVIS is already speaking", null)
                        }
                    }
                    "control" -> result.success(
                        JarvisSessionService.control(
                            call.argument<String>("command")!!, call.argument<String>("section")
                        )
                    )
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
                        setup.requestNotifications()
                        result.success(null)
                    }
                    "openExactAlarms" -> {
                        setup.openExactAlarms()
                        result.success(null)
                    }
                    "openFullScreen" -> {
                        setup.openFullScreen()
                        result.success(null)
                    }
                    "openBattery" -> {
                        setup.openBattery()
                        result.success(null)
                    }
                    "tickSetup" -> {
                        SetupStore(this)
                            .tick(call.argument<String>("name")!!, call.argument<Boolean>("on")!!)
                        result.success(null)
                    }
                    "requestCalendar" -> {
                        setup.requestCalendar()
                        result.success(null)
                    }
                    "saveCity" -> {
                        CityStore(this).city = call.arguments<Map<String, String>>()
                        result.success(null)
                    }
                    else -> if (!DayCalls.handle(this, call, result)) result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        GeminiKeyStore(this).importForTesting()
        super.onCreate(savedInstanceState)
    }

    override fun onResume() {
        super.onResume()
        try {
            ScheduleStore.morning(this).restoreAlarm()
        } catch (e: SecurityException) {
            Log.w(TAG, "The next check can't be set: exact alarms are not allowed")
        }
    }

    override fun onDestroy() {
        voices.close()
        super.onDestroy()
    }

    private fun speakUp(result: MethodChannel.Result, speak: () -> Boolean) {
        voices.stop()
        try {
            if (speak()) result.success(null)
            else result.error("busy", "JARVIS is getting the news", null)
        } catch (e: IllegalStateException) { // The app has left the screen in the meantime.
            result.error("not_on_screen", "JARVIS can only speak while the app is open", null)
        }
    }

    private fun schedule(
        delaySeconds: Long, sentences: List<String>?, result: MethodChannel.Result
    ) = ifAllowed(result) {
        AlarmScheduler.schedule(this, delaySeconds * 1000, sentences)
    }

    private fun ifAllowed(result: MethodChannel.Result, setAlarm: () -> Unit) = try {
        setAlarm()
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
        val morning = ScheduleStore.morning(this)
        val test = ScheduleStore.test(this)
        val now = Instant.now()
        val today = morning.schedule.checksOn(now.atZone(INDIA).toLocalDate())
        return setup.status() + mapOf(
            "scheduledAt" to record.scheduledAt,
            "lastFiredAt" to record.lastFiredAt,
            "lastLateMs" to record.lastLateMs,
            "lastResult" to record.lastResult,
            "session" to JarvisSessionService.state.name.lowercase(),
            "section" to JarvisSessionService.section,
            "story" to JarvisSessionService.story,
            "lastStory" to JarvisSessionService.lastStory,
            "sections" to JarvisSessionService.sections,
            "answering" to JarvisSessionService.answering,
            "geminiKeySaved" to GeminiKeyStore(this).isSaved,
            "lastBriefResult" to record.lastBriefResult,
            "morningOn" to morning.isOn,
            "firstCheck" to timeInIndia(today.first),
            "aloudUntil" to timeInIndia(today.aloudUntil),
            "lastCheckAt" to timeInIndia(today.last),
            "days" to morning.schedule.days.map { it.value }.sorted(),
            "playedToday" to morning.isDone(now),
            "nextCheck" to morning.nextCheck?.toEpochMilli(),
            "lastCheckResult" to CheckLog(this).lastResult(),
            "city" to CityStore(this).city?.get("name"),
            "testOn" to test.isOn,
            "nextTestCheck" to test.nextCheck?.toEpochMilli(),
        )
    }

    /** Like 09:30. */
    private fun timeInIndia(time: Instant) = time.atZone(INDIA).toLocalTime().toString()
}
