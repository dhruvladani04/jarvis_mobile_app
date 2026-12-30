package dev.dhruv.jarvis

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

val INDIA: ZoneId = ZoneId.of("Asia/Kolkata")

/** What a check found out about today's news. */
enum class News { UP, NOT_YET, UNREACHABLE }

/** What JARVIS does after a check. */
enum class CheckAction { READ_ALOUD, NOTIFY, SAY_NOT_YET, SAY_UNREACHABLE, STAY_SILENT }

/**
 * The checks of one day: every [interval] from [first] on. The brief is read aloud at the first
 * five (9:30 to 10:30) and only announced after that, until the last one (2:00 PM). With another
 * first check, everything moves along.
 *
 * No Android code in this file, so all of it can be unit tested.
 */
data class DayChecks(
    val first: Instant,
    val interval: Duration = Duration.ofMinutes(15),
    val neverAloud: Boolean = false, // For testing what happens after 10:30.
) {
    val aloudUntil: Instant = first + interval.multipliedBy(4)
    val last: Instant = first + interval.multipliedBy(18)

    /** The first check later than [time], or null if there are none left. */
    fun nextAfter(time: Instant): Instant? =
        generateSequence(first) { it + interval }.takeWhile { it <= last }.firstOrNull { it > time }

    /** Goes by the planned time, because an alarm can fire a few seconds late. */
    fun decide(planned: Instant, news: News): CheckAction = when {
        news == News.UP && !neverAloud && planned <= aloudUntil -> CheckAction.READ_ALOUD
        news == News.UP -> CheckAction.NOTIFY
        planned != first -> CheckAction.STAY_SILENT
        news == News.NOT_YET -> CheckAction.SAY_NOT_YET
        else -> CheckAction.SAY_UNREACHABLE
    }

    /** True if an alarm came so late, for example after a clock change, that the day is over. */
    fun isOver(now: Instant): Boolean = now >= last + interval
}

/** The daily schedule, in India time. */
data class BriefSchedule(
    val firstCheck: LocalTime = LocalTime.of(9, 30),
    val days: Set<DayOfWeek> = DayOfWeek.entries.toSet(),
) {
    /** Why this schedule can't be used, or null. The limits keep all checks on the same day. */
    val problem: String?
        get() = when {
            firstCheck !in LocalTime.of(5, 0)..LocalTime.of(18, 0) ->
                "Choose a time from 5:00 AM to 6:00 PM"
            days.isEmpty() -> "Choose at least one day"
            else -> null
        }

    fun checksOn(date: LocalDate) = DayChecks(date.atTime(firstCheck).atZone(INDIA).toInstant())

    /**
     * The next check after [time]. [doneOn] is the last day the brief was played or announced,
     * and that day gets no more checks. Null only if no days are chosen.
     */
    fun nextAfter(time: Instant, doneOn: LocalDate?): Instant? {
        val today = time.atZone(INDIA).toLocalDate()
        return (0L..7L).asSequence()
            .map { today.plusDays(it) }
            .filter { it.dayOfWeek in days && it != doneOn }
            .firstNotNullOfOrNull { checksOn(it).nextAfter(time) }
    }
}
