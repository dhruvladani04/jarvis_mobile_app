package dev.dhruv.jarvis

import java.time.Instant
import java.time.ZoneOffset

/** One event of the phone's calendar. All-day events run from midnight to midnight in UTC. */
data class CalendarEvent(
    val title: String,
    val begin: Instant,
    val end: Instant,
    val allDay: Boolean = false,
    val declined: Boolean = false,
    val cancelled: Boolean = false,
)

/**
 * What is left of today in India: events that aren't over yet, all-day ones first. Declined and
 * cancelled events don't count.
 *
 * No Android code in this file, so all of it can be unit tested.
 */
fun remainingToday(events: List<CalendarEvent>, now: Instant): List<CalendarEvent> {
    val today = now.atZone(INDIA).toLocalDate()
    val midnight = today.plusDays(1).atStartOfDay(INDIA).toInstant()
    val todayInUtc = today.atStartOfDay(ZoneOffset.UTC).toInstant()
    return events
        .filter { !it.declined && !it.cancelled }
        .filter {
            if (it.allDay) it.begin <= todayInUtc && it.end > todayInUtc
            // Some events are a single moment, so the beginning counts as well.
            else it.begin < midnight && (it.end > now || it.begin >= now)
        }
        .sortedWith(compareBy({ !it.allDay }, { it.begin }))
}
