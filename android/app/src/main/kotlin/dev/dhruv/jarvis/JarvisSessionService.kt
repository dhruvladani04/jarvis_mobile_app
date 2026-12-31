package dev.dhruv.jarvis

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import java.time.Instant
import java.time.LocalDate
import java.util.Locale

const val TAG = "JARVIS"

/** Sound that follows the alarm volume, whatever the media volume is. */
fun alarmAudio(contentType: Int): AudioAttributes = AudioAttributes.Builder()
    .setUsage(AudioAttributes.USAGE_ALARM)
    .setContentType(contentType)
    .build()

/**
 * Plays a chime, then speaks a list of sentences on the alarm volume, with Pause and Stop
 * on the lock screen. The sentences come with the alarm, or from the saved script. It also
 * carries out the checks of a schedule, which stay silent unless there is something to say, and
 * says answers from the app. A brief waits, paused, while an answer is spoken.
 *
 * Everything runs on the main thread; speech callbacks are posted there first.
 */
class JarvisSessionService : Service() {

    companion object {
        const val ACTION_START = "dev.dhruv.jarvis.START"
        const val ACTION_CHECK = "dev.dhruv.jarvis.CHECK"
        const val ACTION_TEST_CHECK = "dev.dhruv.jarvis.TEST_CHECK"
        private const val ACTION_PLAY_BRIEF = "dev.dhruv.jarvis.PLAY_BRIEF"
        private const val ACTION_PLAY_DAY = "dev.dhruv.jarvis.PLAY_DAY"
        private const val ACTION_SAY = "dev.dhruv.jarvis.SAY"
        const val EXTRA_SENTENCES = "sentences"
        const val EXTRA_SCHEDULED_AT = "scheduledAt"
        private const val EXTRA_IS_TEST = "isTest"

        const val ACTION_PAUSE = "dev.dhruv.jarvis.PAUSE"
        const val ACTION_RESUME = "dev.dhruv.jarvis.RESUME"
        const val ACTION_STOP = "dev.dhruv.jarvis.STOP"

        private const val CHANNEL_ID = "session"
        private const val SESSION_NOTIFICATION = 1
        private const val ERROR_NOTIFICATION = 2
        private const val QUIET_CHANNEL_ID = "quiet"
        private const val CHECK_NOTIFICATION = 3
        private const val READY_NOTIFICATION = 4
        private const val ALARM_NOTIFICATION = 5

        private const val WAKE_LOCK_LIMIT_MS = 10 * 60_000L
        private const val INIT_LIMIT_MS = 20_000L
        private const val SENTENCE_LIMIT_MS = 60_000L
        private const val PAUSE_LIMIT_MS = 30 * 60_000L
        private const val LONG_PAUSE = "Stopped after a long pause"

        // For the screens. Only used on the main thread.
        var state = State.IDLE
            private set(value) {
                field = value
                onChange?.invoke()
            }

        /** The part of the news being read, or null outside the brief. */
        var section: String? = null
            private set(value) {
                field = value
                onChange?.invoke()
            }

        /** The number of the news story being read, or null outside a story. */
        val story: Int? get() = running?.place?.run { lines.getOrNull(index)?.story }

        /** The last story of the saved brief that was read, or null. */
        var lastStory: Int? = null
            private set

        /** The sections of what is being read, in order. */
        val sections: List<String>
            get() = running?.place?.lines.orEmpty()
                .map { it.section }.filter { it.isNotEmpty() }.distinct()

        /** True while an answer is spoken, or paused halfway. */
        val answering: Boolean get() = running?.run { active && (waiting != null || isAnswer) } ?: false

        /** The service while it exists, for the app's own screens. */
        private var running: JarvisSessionService? = null

        /** Told when [state] or [section] changes. */
        var onChange: (() -> Unit)? = null

        /**
         * Carries out a command from the app: pause, resume, stop, next, repeat or skipTo a
         * section. False if there is nothing it applies to.
         */
        fun control(command: String, section: String?): Boolean =
            running?.takeIf { it.active }?.obey(command, section) ?: false

        /** Reads the saved script aloud. Call it while the app is on screen. */
        fun playBrief(context: Context) = play(context, ACTION_PLAY_BRIEF)

        /**
         * Reads the saved day briefing aloud. Call it while the app is on screen. False if JARVIS is
         * getting the news.
         */
        fun playDay(context: Context): Boolean = speakUp(
            { startDay() }, { play(context, ACTION_PLAY_DAY) }
        )

        /** Says an answer, on the same terms as [playDay]. */
        fun say(context: Context, sentences: List<String>): Boolean = speakUp(
            { say(sentences.map { ScriptLine(it) }) },
            { play(context, ACTION_SAY) { putExtra(EXTRA_SENTENCES, ArrayList(sentences)) } }
        )

        private fun speakUp(inSession: JarvisSessionService.() -> Unit, start: () -> Unit): Boolean {
            if (state == State.PREPARING) return false
            val session = running?.takeIf { it.active }
            if (session != null) session.inSession() else start()
            return true
        }

        private fun play(context: Context, action: String, extras: Intent.() -> Unit = {}) {
            context.startForegroundService(
                Intent(context, JarvisSessionService::class.java).setAction(action).apply(extras)
            )
            state = State.SPEAKING // So a quick second tap is already refused.
        }
    }

    enum class State { IDLE, PREPARING, SPEAKING, PAUSED }

    /** The check that started this session, and what JARVIS has done about it so far. */
    private class Check(val schedule: ScheduleStore, val planned: Instant) {
        var did: String? = null
    }

    private val handler = Handler(Looper.getMainLooper())
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val audio by lazy { getSystemService(AudioManager::class.java) }
    private val wakeLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "jarvis:session")
            .apply { setReferenceCounted(false) }
    }

    private class Place(val lines: List<ScriptLine>, val index: Int)

    private var lines: List<ScriptLine> = emptyList()
    private var index = 0

    /** Where the brief goes on after the answer that is being spoken, or null without one. */
    private var waiting: Place? = null

    /** Where the brief is, also during an answer. */
    private val place get() = waiting ?: Place(lines, index)

    /** True for a session that only says an answer. */
    private var isAnswer = false
    private var active = false
    private var isBrief = false
    private var fromAlarm = false
    private var check: Check? = null

    /** The check whose notification you tapped to start this brief. */
    private var announcedBy: Check? = null
    private var newsChecker: NewsChecker? = null

    /** True while a check runs that you shouldn't notice. */
    private var quiet = false

    /** True while a brief you didn't start yourself is read on a phone that was locked. */
    private var showsAlarm = false
    private var background: BackgroundBrief? = null
    private var buildTime: String? = null
    private var paused = false
    private var pausedByFocusLoss = false

    /** When the pause has lasted too long, or null if it may go on. Counts time asleep too. */
    private var pauseEndsAt: Long? = null
    private var chimeDone = false
    private var speechReady = false
    private var usingChosenVoice = false
    private var chosenVoiceMissing = false

    /** Goes up whenever speech is stopped, so late callbacks from older speech are ignored. */
    private var generation = 0

    private var tts: TextToSpeech? = null
    private var chime: MediaPlayer? = null
    private var watchdog: Runnable? = null

    private val focusRequest by lazy {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(alarmAudio(AudioAttributes.CONTENT_TYPE_SPEECH))
            .setOnAudioFocusChangeListener(::onFocusChange, handler)
            .build()
    }

    override fun onCreate() {
        super.onCreate()
        running = this
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        Log.i(TAG, "Service action: ${action?.substringAfterLast('.')}")
        when {
            action == ACTION_START -> startAlarm(intent)
            action == ACTION_CHECK -> startCheck(intent, isTest = false)
            action == ACTION_TEST_CHECK -> startCheck(intent, isTest = true)
            action == ACTION_PLAY_BRIEF -> if (!active) startBrief(intent)
            action == ACTION_PLAY_DAY -> startDay()
            action == ACTION_SAY -> say(
                intent.getStringArrayListExtra(EXTRA_SENTENCES).orEmpty().map { ScriptLine(it) }
            )
            !active -> stopSelf()
            action == ACTION_PAUSE -> pause(byFocusLoss = false)
            action == ACTION_RESUME -> resume()
            action == ACTION_STOP -> dismiss("Stopped by you")
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseSession()
        if (running === this) running = null
        Log.i(TAG, "Service destroyed")
        super.onDestroy()
    }

    // --- Session ---

    private fun startAlarm(intent: Intent) {
        val now = System.currentTimeMillis()
        val late = now - intent.getLongExtra(EXTRA_SCHEDULED_AT, now)
        val busy = isBusy()
        AlarmRecord(this).apply {
            alarmFired(now, late)
            lastResult = if (busy) "Skipped, JARVIS was busy" else "Started, not finished"
        }
        if (busy) {
            Log.i(TAG, "Alarm skipped, JARVIS is busy")
            return
        }
        val sentences = intent.getStringArrayListExtra(EXTRA_SENTENCES)
        openSession(brief = sentences == null, alarm = true)
        Log.i(TAG, "Session started, alarm was $late ms late")
        if (sentences != null) return speak(sentences.map { ScriptLine(it) })
        buildBrief { problem -> if (problem == null) speakBrief() else fail(problem) }
    }

    private fun startCheck(intent: Intent, isTest: Boolean) {
        val now = Instant.now()
        val planned = Instant.ofEpochMilli(
            intent.getLongExtra(EXTRA_SCHEDULED_AT, now.toEpochMilli())
        )
        val schedule = ScheduleStore.of(this, isTest)
        // First of all, so that nothing that goes wrong below can end the schedule.
        try {
            schedule.setNextAlarm(maxOf(now, planned))
        } catch (e: SecurityException) {
            Log.e(TAG, "The next check can't be set", e)
        }
        val log = CheckLog(this)
        log.fired(planned, now, isTest)
        // Any brief announced earlier is from another day, because its day gets no more checks.
        if (!isTest) notifications.cancel(READY_NOTIFICATION)
        if (isBusy()) {
            Log.i(TAG, "Check skipped, JARVIS is busy")
            return log.result(planned, isTest, "Skipped, JARVIS was busy")
        }
        openSession(brief = false, alarm = false, quiet = true)
        val thisCheck = Check(schedule, planned)
        check = thisCheck
        state = State.PREPARING
        Log.i(TAG, "Check planned for ${planned.atZone(INDIA).toLocalTime()}")
        when {
            schedule.isDone(planned) -> finish("Already played today")
            schedule.checksFor(planned).isOver(now) -> finish("The alarm came too late")
            else -> newsChecker = NewsChecker { news ->
                newsChecker = null
                onNews(thisCheck, schedule.pretend(news))
            }.also { it.start() }
        }
    }

    private fun onNews(check: Check, news: News) {
        val checks = check.schedule.checksFor(check.planned)
        val action = checks.decide(check.planned, news)
        Log.i(TAG, "News: $news, so: $action")
        when (action) {
            CheckAction.READ_ALOUD -> buildBrief { problem ->
                if (problem == null) speakBrief() else onBuildFailed(check, checks, problem)
            }
            CheckAction.NOTIFY -> buildBrief { problem ->
                if (problem == null) announceBrief(check) else onBuildFailed(check, checks, problem)
            }
            CheckAction.SAY_NOT_YET -> {
                check.did = "Said the news isn't out yet"
                speak(listOf(ScriptLine("Today's news isn't out yet. I'll keep checking.")))
            }
            CheckAction.SAY_UNREACHABLE -> sayUnreachable(check)
            CheckAction.STAY_SILENT ->
                finish(if (news == News.NOT_YET) "Not out yet" else "No internet")
        }
    }

    /** Treated like no internet: said at the first check only, and the next check tries again. */
    private fun onBuildFailed(check: Check, checks: DayChecks, problem: String) {
        if (check.planned == checks.first) sayUnreachable(check) else finish("Failed: $problem")
    }

    private fun sayUnreachable(check: Check) {
        check.did = "Said the news couldn't be checked"
        speak(listOf(ScriptLine("I couldn't check the news. I'll keep trying.")))
    }

    private fun announceBrief(check: Check) {
        val visible = notifications.areNotificationsEnabled() &&
            notifications.getNotificationChannel(QUIET_CHANNEL_ID)?.importance !=
            NotificationManager.IMPORTANCE_NONE
        notifications.notify(
            READY_NOTIFICATION,
            Notification.Builder(this, QUIET_CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_jarvis)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentTitle("JARVIS")
                .setContentText("Today's news brief is ready, tap to play")
                .setAutoCancel(true)
                .setContentIntent(
                    PendingIntent.getForegroundService(
                        this, 0,
                        Intent(this, JarvisSessionService::class.java)
                            .setAction(ACTION_PLAY_BRIEF)
                            .putExtra(EXTRA_SCHEDULED_AT, check.planned.toEpochMilli())
                            .putExtra(EXTRA_IS_TEST, check.schedule.isTest),
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                    )
                )
                .build()
        )
        check.schedule.markDone(check.planned)
        finish(
            if (visible) "Showed the notification" else "Brief ready, but notifications are off"
        )
    }

    /** Has Dart write a new script. Gives null when it's ready, or what went wrong. */
    private fun buildBrief(done: (String?) -> Unit) {
        state = State.PREPARING
        lastStory = null // The new brief has other stories.
        updateNotification()
        val startedAt = SystemClock.elapsedRealtime()
        background = BackgroundBrief(this) { problem ->
            background = null
            val seconds = "%.1f s".format(Locale.US, (SystemClock.elapsedRealtime() - startedAt) / 1000.0)
            Log.i(TAG, "Background build took $seconds: ${problem ?: "ready"}")
            buildTime = seconds
            done(problem)
        }.also { it.start() }
    }

    private fun startBrief(intent: Intent) {
        lastStory = null
        openSession(brief = true, alarm = false)
        if (intent.hasExtra(EXTRA_SCHEDULED_AT)) {
            announcedBy = Check(
                ScheduleStore.of(this, intent.getBooleanExtra(EXTRA_IS_TEST, false)),
                Instant.ofEpochMilli(intent.getLongExtra(EXTRA_SCHEDULED_AT, 0))
            )
        }
        Log.i(TAG, "Session started by ${if (announcedBy == null) "Play now" else "the notification"}")
        notifications.cancel(READY_NOTIFICATION)
        // The saved script can be today's even if the notification is older.
        val announcedOn = announcedBy?.planned?.atZone(INDIA)?.toLocalDate()
        if (announcedOn != null && announcedOn != LocalDate.now(INDIA)) {
            return fail("This news brief is out of date, so it wasn't played.")
        }
        speakBrief()
    }

    /** On its own, or while a brief waits. */
    private fun startDay() {
        Log.i(TAG, "My day")
        val day = try {
            BriefScript.load(filesDir, "day.json")
        } catch (e: BriefScript.Unusable) {
            // Never at the cost of a brief that waits.
            if (active) return say(listOf(ScriptLine(e.message)))
            openSession(brief = false, alarm = false)
            return fail(e.message)
        }
        say(day)
    }

    private fun say(answer: List<ScriptLine>) {
        if (answer.isEmpty()) return
        if (active) {
            // Only a brief is worth going back to. A newer answer replaces an older one.
            if (isBrief && waiting == null) waiting = place
            Log.i(TAG, "Answering, brief waits: ${waiting != null}")
            lines = answer
            return goTo(0)
        }
        openSession(brief = false, alarm = false)
        isAnswer = true
        chimeDone = true // You are already listening.
        Log.i(TAG, "Session started by an answer")
        speak(answer)
    }

    /** The answer is over, so the brief is back, paused until you want it to go on. */
    private fun backToBrief(brief: Place) {
        lines = brief.lines
        index = brief.index
        waiting = null
        pause(byFocusLoss = false)
    }

    private fun speakBrief() {
        isBrief = true
        AlarmRecord(this).lastBriefResult = "Started, not finished"
        speakScript("script.json")
    }

    private fun speakScript(name: String) {
        val lines = try {
            BriefScript.load(filesDir, name)
        } catch (e: BriefScript.Unusable) {
            return fail(e.message)
        }
        showsAlarm = (check != null || fromAlarm) && isLocked()
        speak(lines)
    }

    private fun isLocked() = getSystemService(KeyguardManager::class.java).isKeyguardLocked ||
        !getSystemService(PowerManager::class.java).isInteractive

    private fun openSession(brief: Boolean, alarm: Boolean, quiet: Boolean = false) {
        wakeLock.acquire(WAKE_LOCK_LIMIT_MS)
        isBrief = brief
        fromAlarm = alarm
        this.quiet = quiet
        showsAlarm = false
        lines = emptyList()
        waiting = null
        isAnswer = false
        check = null
        announcedBy = null
        buildTime = null
        index = 0
        paused = false
        pausedByFocusLoss = false
        pauseEndsAt = null
        chimeDone = false
        speechReady = false
        usingChosenVoice = false
        chosenVoiceMissing = false
        active = true
        state = State.SPEAKING
        showForeground()
    }

    private fun speak(newLines: List<ScriptLine>) {
        lines = newLines
        if (lines.isEmpty()) return fail("There was nothing to say.")
        state = State.SPEAKING
        if (quiet || showsAlarm) {
            quiet = false
            showForeground() // Now with the notification that has the buttons.
        } else {
            updateNotification()
        }
        wakeLock.acquire(WAKE_LOCK_LIMIT_MS) // Starts the limit again after a slow download.
        requestFocus()
        startSpeechEngine()
        if (!chimeDone) playChime()
    }

    private fun obey(command: String, section: String?): Boolean {
        if (command == "stop") {
            dismiss("Stopped by you")
            return true
        }
        if (state == State.PREPARING) return false // Nothing is being read yet.
        Log.i(TAG, "Command: $command")
        // These are about the brief, so they end the answer. Repeat says the answer again.
        waiting?.takeIf { command == "next" || command == "skipTo" }?.let(::backToBrief)
        when (command) {
            "pause" -> pause(byFocusLoss = false)
            "resume" -> resume()
            "next" -> goTo(lines.nextFrom(index))
            "repeat" -> goTo(lines.repeatFrom(index))
            "skipTo" -> goTo(lines.startOf(section) ?: return false)
            else -> return false
        }
        return true
    }

    /** Goes on from another sentence, also after a pause. Null means that nothing is left. */
    private fun goTo(line: Int?) {
        if (line == null) return dismiss("Finished")
        index = line
        if (paused) return resume()
        disarmWatchdog()
        generation++
        tts?.stop()
        if (speechReady) speakWhenReady() else armInitWatchdog()
    }

    private fun pause(byFocusLoss: Boolean) {
        if (state == State.PREPARING) return // Nothing to pause yet.
        if (paused) {
            // A tap on Pause also cancels the automatic resume after an interruption.
            if (!byFocusLoss) {
                pausedByFocusLoss = false
                limitPause()
            }
            return
        }
        paused = true
        state = State.PAUSED
        pausedByFocusLoss = byFocusLoss
        disarmWatchdog()
        generation++
        tts?.stop()
        stopChime()
        chimeDone = true
        // Keep the focus request after an interruption, so Android tells us when it ends.
        if (!byFocusLoss) audio.abandonAudioFocusRequest(focusRequest)
        updateNotification()
        Log.i(TAG, "Paused at sentence ${index + 1}")
        if (!byFocusLoss) limitPause()
        wakeLock.release()
    }

    /**
     * A forgotten pause would keep every later check from running. The timer stands still while
     * the phone sleeps, so [isBusy] looks at the time as well.
     */
    private fun limitPause() {
        if (!paused || pauseEndsAt != null) return
        pauseEndsAt = SystemClock.elapsedRealtime() + PAUSE_LIMIT_MS
        handler.postDelayed(pauseTimer, PAUSE_LIMIT_MS)
    }

    private val pauseTimer = Runnable { dismiss(LONG_PAUSE) }

    /** True while a session is open, after ending one that was paused for too long. */
    private fun isBusy(): Boolean {
        val endsAt = pauseEndsAt
        if (active && endsAt != null && SystemClock.elapsedRealtime() >= endsAt) {
            countAsPlayed()
            endSession(LONG_PAUSE)
        }
        return active
    }

    private fun resume() {
        if (!paused) return
        wakeLock.acquire(WAKE_LOCK_LIMIT_MS)
        paused = false
        state = State.SPEAKING
        pausedByFocusLoss = false
        pauseEndsAt = null
        handler.removeCallbacks(pauseTimer)
        requestFocus()
        updateNotification()
        Log.i(TAG, "Resumed from sentence ${index + 1}")
        if (speechReady) speakWhenReady() else armInitWatchdog()
    }

    private fun dismiss(result: String) {
        countAsPlayed()
        finish(result)
    }

    /** You were there for the scheduled brief, even if its first sentence never started. */
    private fun countAsPlayed() {
        val check = check ?: return
        if (isBrief && check.did == null) check.schedule.markDone(check.planned)
    }

    private fun finish(result: String) {
        endSession(result)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Records how the session ended, but leaves the service running for the next one. */
    private fun endSession(result: String) {
        Log.i(TAG, "Session ended: $result")
        AlarmRecord(this).apply {
            if (isBrief) lastBriefResult = result
            if (fromAlarm) lastResult = result + buildTime?.let { " (background work took $it)" }.orEmpty()
        }
        check?.let {
            // Without a "did", the result itself says what happened.
            val did = it.did ?: result
            val detail = result.takeIf { r -> r != did && r != "Finished" }?.let { r -> ": $r" }
            val build = buildTime?.let { time -> " (script took $time)" }
            CheckLog(this).result(
                it.planned, it.schedule.isTest, did + detail.orEmpty() + build.orEmpty()
            )
        }
        releaseSession()
    }

    private fun fail(message: String) {
        Log.e(TAG, "Session failed: $message")
        notifications.notify(
            ERROR_NOTIFICATION,
            baseNotification()
                .setContentTitle("JARVIS couldn't speak")
                .setContentText(message)
                .setStyle(Notification.BigTextStyle().bigText(message))
                .setAutoCancel(true)
                .build()
        )
        finish("Failed: $message")
    }

    private fun releaseSession() {
        active = false
        state = State.IDLE
        section = null
        generation++
        handler.removeCallbacksAndMessages(null)
        watchdog = null
        newsChecker?.cancel()
        newsChecker = null
        background?.cancel()
        background = null
        stopChime()
        tts?.stop()
        tts?.shutdown()
        tts = null
        audio.abandonAudioFocusRequest(focusRequest)
        if (wakeLock.isHeld) wakeLock.release()
    }

    // --- Chime and speech ---

    private fun playChime() {
        val player = MediaPlayer.create(
            this, R.raw.chime, alarmAudio(AudioAttributes.CONTENT_TYPE_SONIFICATION),
            audio.generateAudioSessionId()
        )
        if (player == null) {
            Log.w(TAG, "Chime could not be loaded, going straight to speech")
            onChimeDone()
            return
        }
        chime = player
        player.setOnCompletionListener { onChimeDone() }
        player.setOnErrorListener { _, what, extra ->
            Log.w(TAG, "Chime failed ($what, $extra), going straight to speech")
            onChimeDone()
            true
        }
        player.start()
        Log.i(TAG, "Chime playing")
    }

    private fun onChimeDone() {
        stopChime()
        chimeDone = true
        speakWhenReady()
    }

    private fun stopChime() {
        chime?.release()
        chime = null
    }

    private fun startSpeechEngine() {
        armInitWatchdog()
        // Posted, because Android can call back before the constructor has returned.
        tts = TextToSpeech(applicationContext) { status ->
            handler.post { if (active && tts != null) onSpeechInit(status) }
        }
        Log.i(TAG, "Speech engine starting")
    }

    private fun onSpeechInit(status: Int) {
        val engine = tts ?: return
        if (status != TextToSpeech.SUCCESS) {
            return fail("The speech engine didn't start (code $status). Check Text-to-speech in Settings.")
        }
        disarmWatchdog()

        if (!useChosenVoice(engine) && !useDefaultVoice(engine)) {
            return fail("English voice data is missing. Install it from Text-to-speech in Settings.")
        }
        if (engine.setAudioAttributes(alarmAudio(AudioAttributes.CONTENT_TYPE_SPEECH)) !=
            TextToSpeech.SUCCESS
        ) {
            return fail("The speech engine refused the alarm volume.")
        }
        engine.setOnUtteranceProgressListener(speechListener)
        Log.i(TAG, "Speech ready: ${engine.defaultEngine}, voice ${engine.voice?.name}")
        speechReady = true
        speakWhenReady()
    }

    private fun useChosenVoice(engine: TextToSpeech): Boolean {
        val name = VoiceStore(this).chosen ?: return false
        val voice = VoiceCatalog.find(engine, name)
        usingChosenVoice = voice != null && engine.setVoice(voice) == TextToSpeech.SUCCESS
        if (!usingChosenVoice) reportChosenVoiceMissing(name)
        return usingChosenVoice
    }

    private fun useDefaultVoice(engine: TextToSpeech): Boolean =
        listOf(Locale.forLanguageTag("en-IN"), Locale.US)
            .any { engine.setLanguage(it) >= TextToSpeech.LANG_AVAILABLE }

    private fun reportChosenVoiceMissing(name: String?) {
        Log.w(TAG, "Chosen voice $name can't be used, falling back to the default")
        chosenVoiceMissing = true
        updateNotification()
    }

    /** Speaks the current sentence once the chime is over and the engine is ready. */
    private fun speakWhenReady() {
        val engine = tts ?: return
        if (!active || paused || !chimeDone || !speechReady) return
        if (index >= lines.size) {
            waiting?.let { return backToBrief(it) }
            return finish(
                if (chosenVoiceMissing) "Finished, but your chosen voice is missing" else "Finished"
            )
        }

        armWatchdog(SENTENCE_LIMIT_MS, "The speech engine stopped responding.")
        Log.i(TAG, "Speaking sentence ${index + 1} of ${lines.size}")
        if (waiting == null) {
            lines[index].story?.let { lastStory = it }
            section = lines[index].section.ifEmpty { null }
        }
        val queued = engine.speak(
            lines[index].text, TextToSpeech.QUEUE_FLUSH, null, "$generation:$index"
        )
        if (queued != TextToSpeech.SUCCESS) fail("The speech engine refused to speak.")
    }

    /** From here on the morning brief counts as played, even if you stop it. */
    private fun onSpeechStarted() {
        announcedBy?.let {
            CheckLog(this).played(it.planned, it.schedule.isTest, Instant.now())
            announcedBy = null
        }
        val check = check ?: return
        if (!isBrief || check.did != null) return
        check.did = "Read aloud"
        check.schedule.markDone(check.planned)
        CheckLog(this).played(check.planned, check.schedule.isTest, Instant.now())
    }

    private val speechListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) = ifCurrent(utteranceId) { onSpeechStarted() }

        override fun onDone(utteranceId: String) = ifCurrent(utteranceId) {
            disarmWatchdog()
            index++
            speakWhenReady()
        }

        @Deprecated("Replaced by onError(String, Int), but still abstract")
        override fun onError(utteranceId: String) = onError(utteranceId, TextToSpeech.ERROR)

        override fun onError(utteranceId: String, errorCode: Int) = ifCurrent(utteranceId) {
            val engine = tts
            if (usingChosenVoice && engine != null && useDefaultVoice(engine)) {
                // The voice was listed but doesn't work, so say this sentence again without it.
                usingChosenVoice = false
                reportChosenVoiceMissing(VoiceStore(this@JarvisSessionService).chosen)
                generation++
                return@ifCurrent speakWhenReady()
            }
            fail(
                if (errorCode == TextToSpeech.ERROR_NOT_INSTALLED_YET) {
                    "The voice data isn't downloaded yet. Install it from Text-to-speech in Settings."
                } else {
                    "Speech failed (code $errorCode)."
                }
            )
        }

        private fun ifCurrent(utteranceId: String, block: () -> Unit) {
            handler.post { if (active && utteranceId == "$generation:$index") block() }
        }
    }

    // --- Watchdog: if the engine goes quiet, say so instead of hanging ---

    private fun armInitWatchdog() =
        armWatchdog(INIT_LIMIT_MS, "The speech engine didn't start in time.")

    private fun armWatchdog(limitMs: Long, message: String) {
        disarmWatchdog()
        watchdog = Runnable { fail(message) }.also { handler.postDelayed(it, limitMs) }
    }

    private fun disarmWatchdog() {
        watchdog?.let(handler::removeCallbacks)
        watchdog = null
    }

    // --- Audio ---

    private fun requestFocus() {
        // An alarm should be heard even if focus is refused, so this only logs.
        val granted =
            audio.requestAudioFocus(focusRequest) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        Log.i(TAG, "Audio focus granted: $granted, alarm volume ${alarmVolume()}")
    }

    private fun onFocusChange(change: Int) {
        if (!active) return
        Log.i(TAG, "Audio focus change: $change")
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> pause(byFocusLoss = true)
            AudioManager.AUDIOFOCUS_LOSS -> {
                // Another app is playing now, and Android won't say when it stops.
                pause(byFocusLoss = true)
                limitPause()
            }
            AudioManager.AUDIOFOCUS_GAIN -> if (pausedByFocusLoss) resume()
        }
    }

    private fun alarmVolume() = audio.getStreamVolume(AudioManager.STREAM_ALARM)

    // --- Notification ---

    private fun showForeground() {
        notifications.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, "JARVIS speaking", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                setSound(null, null) // The chime is played by the service.
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
        notifications.createNotificationChannel(
            NotificationChannel(
                QUIET_CHANNEL_ID, "Checks and tap to play", NotificationManager.IMPORTANCE_LOW
            )
        )
        if (!quiet) notifications.cancel(ERROR_NOTIFICATION)
        val notification = if (quiet) checkNotification() else sessionNotification()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(
                notificationId, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(notificationId, notification)
        }
    }

    /**
     * Different ids, so going from a silent check to speaking shows a new notification. Android
     * also opens the alarm screen for a new one only.
     */
    private val notificationId
        get() = when {
            quiet -> CHECK_NOTIFICATION
            showsAlarm -> ALARM_NOTIFICATION
            else -> SESSION_NOTIFICATION
        }

    private fun updateNotification() {
        if (!quiet) notifications.notify(notificationId, sessionNotification())
    }

    private fun checkNotification(): Notification =
        Notification.Builder(this, QUIET_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_jarvis)
            .setContentTitle("JARVIS")
            .setContentText("Checking for today's news")
            .build()

    private fun sessionNotification(): Notification {
        val text = when {
            alarmVolume() == 0 -> "Alarm volume is at zero, so you won't hear this"
            state == State.PREPARING -> "Getting today's news"
            paused -> "Paused"
            chosenVoiceMissing -> "Speaking in the default voice, because yours is missing"
            else -> "Speaking"
        }
        val toggle =
            if (paused) action("Resume", ACTION_RESUME) else action("Pause", ACTION_PAUSE)
        return baseNotification()
            .setContentTitle("JARVIS")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .apply { if (state != State.PREPARING) addAction(toggle) }
            .addAction(action("Stop", ACTION_STOP))
            .apply { if (showsAlarm) setFullScreenIntent(alarmScreen(), true) }
            .apply {
                if (Build.VERSION.SDK_INT >= 31) {
                    setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
                }
            }
            .build()
    }

    /** Without the permission, Android shows a normal notification instead. */
    private fun alarmScreen(): PendingIntent = PendingIntent.getActivity(
        this, 0,
        Intent(this, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE
    )

    private fun baseNotification(): Notification.Builder =
        Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_jarvis)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(
                PendingIntent.getActivity(
                    this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
                )
            )

    private fun action(label: String, action: String): Notification.Action =
        Notification.Action.Builder(
            Icon.createWithResource(this, R.drawable.ic_stat_jarvis),
            label,
            PendingIntent.getService(
                this, 0, Intent(this, JarvisSessionService::class.java).setAction(action),
                PendingIntent.FLAG_IMMUTABLE
            )
        ).build()
}
