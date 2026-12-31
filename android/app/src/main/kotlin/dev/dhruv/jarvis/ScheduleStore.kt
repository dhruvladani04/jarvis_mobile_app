package dev.dhruv.jarvis

import android.content.Context
import android.util.Log
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

/**
 * Kotlin's own copy of a schedule, and its next alarm. The morning schedule and the test schedule
 * have separate settings and alarms, so testing never changes the real one.
 */
class ScheduleStore private constructor(private val context: Context, val isTest: Boolean) {

    companion object {
        fun morning(context: Context) = ScheduleStore(context, isTest = false)
        fun test(context: Context) = ScheduleStore(context, isTest = true)
        fun of(context: Context, isTest: Boolean) = ScheduleStore(context, isTest)
    }

    private val prefs = context.getSharedPreferences(
        if (isTest) "test_schedule" else "schedule", Context.MODE_PRIVATE
    )

    val isOn: Boolean get() = prefs.getBoolean("on", false)

    val nextCheck: Instant?
        get() = if (prefs.contains("next")) Instant.ofEpochMilli(prefs.getLong("next", 0)) else null

    /** The time and days of the morning schedule, also while it's off. */
    var schedule: BriefSchedule
        get() {
            val default = BriefSchedule()
            return BriefSchedule(
                prefs.getString("firstCheck", null)?.let(LocalTime::parse) ?: default.firstCheck,
                prefs.getString("days", null)?.split(",")?.filter { it.isNotEmpty() }
                    ?.map(DayOfWeek::valueOf)?.toSet()?.ifEmpty { null } ?: default.days
            )
        }
        set(value) {
            prefs.edit()
                .putString("firstCheck", value.firstCheck.toString())
                .putString("days", value.days.joinToString(",") { it.name })
                .apply()
            setNextAlarm(Instant.now())
        }

    /** The first check if this schedule were saved now. */
    fun preview(schedule: BriefSchedule): Instant? = schedule.nextAfter(Instant.now(), doneOn())

    fun turnOn() {
        prefs.edit().putBoolean("on", true).apply()
        setNextAlarm(Instant.now())
    }

    /** Starts in 2 minutes, then checks every minute. */
    fun startTest(pretendMissing: Int, neverAloud: Boolean) {
        prefs.edit()
            .putBoolean("on", true)
            .putLong("first", Instant.now().plusSeconds(120).toEpochMilli())
            .putInt("pretendMissing", pretendMissing)
            .putBoolean("neverAloud", neverAloud)
            .apply()
        setNextAlarm(Instant.now())
    }

    fun turnOff() {
        prefs.edit().putBoolean("on", false).remove("next").apply()
        AlarmScheduler.cancelCheck(context, isTest)
    }

    fun checksFor(planned: Instant): DayChecks =
        if (isTest) testChecks() else schedule.checksOn(planned.atZone(INDIA).toLocalDate())

    /** Sets the alarm for the first check after [time], or none if there are no more. */
    fun setNextAlarm(time: Instant) {
        if (!isOn) return
        val next = if (isTest) testChecks().nextAfter(time) else schedule.nextAfter(time, doneOn())
        if (next == null) return turnOff()
        AlarmScheduler.setCheck(context, next, isTest)
        prefs.edit().putLong("next", next.toEpochMilli()).apply()
        Log.i(TAG, "Next ${if (isTest) "test " else ""}check: ${next.atZone(INDIA)}")
    }

    /** Sets the alarm again if it was lost, for example after a force stop. */
    fun restoreAlarm() {
        if (!isOn) return
        val overdue = nextCheck?.isBefore(Instant.now().minusSeconds(60)) ?: true
        if (overdue || !AlarmScheduler.isCheckSet(context, isTest)) setNextAlarm(Instant.now())
    }

    fun isDone(planned: Instant): Boolean =
        !isTest && doneOn() == planned.atZone(INDIA).toLocalDate()

    /** The brief was played or announced, so there are no more checks that day. */
    fun markDone(planned: Instant) {
        if (isTest) return turnOff()
        prefs.edit()
            .putString("doneOn", planned.atZone(INDIA).toLocalDate().toString())
            .apply()
        setNextAlarm(Instant.now())
    }

    /** For testing: hides the news for the first few checks. */
    fun pretend(news: News): News {
        val left = prefs.getInt("pretendMissing", 0)
        if (!isTest || left <= 0) return news
        prefs.edit().putInt("pretendMissing", left - 1).apply()
        return News.NOT_YET
    }

    private fun testChecks() = DayChecks(
        Instant.ofEpochMilli(prefs.getLong("first", 0)),
        Duration.ofMinutes(1),
        prefs.getBoolean("neverAloud", false)
    )

    private fun doneOn(): LocalDate? = prefs.getString("doneOn", null)?.let(LocalDate::parse)
}
