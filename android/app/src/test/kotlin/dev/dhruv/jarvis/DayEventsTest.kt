package dev.dhruv.jarvis

import java.time.Instant
import java.time.LocalDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class DayEventsTest {

    private val now = india("2026-12-31T09:30")

    private fun india(time: String): Instant = LocalDateTime.parse(time).atZone(INDIA).toInstant()

    private fun event(title: String, begin: String, end: String) =
        CalendarEvent(title, india(begin), india(end))

    private fun allDay(title: String, begin: String, end: String) = CalendarEvent(
        title, Instant.parse("${begin}T00:00:00Z"), Instant.parse("${end}T00:00:00Z"), allDay = true
    )

    private fun titles(vararg events: CalendarEvent) =
        remainingToday(events.toList(), now).map { it.title }

    @Test
    fun onlyWhatIsLeftOfTodayInOrder() = assertEquals(
        listOf("running", "moment", "noon", "late"),
        titles(
            event("late", "2026-12-31T23:30", "2027-01-01T00:30"),
            event("noon", "2026-12-31T12:00", "2026-12-31T13:00"),
            event("over", "2026-12-31T08:00", "2026-12-31T09:30"),
            event("running", "2026-12-31T09:00", "2026-12-31T10:00"),
            event("moment", "2026-12-31T09:30", "2026-12-31T09:30"),
            event("tomorrow", "2027-01-01T00:00", "2027-01-01T01:00"),
        )
    )

    @Test
    fun declinedAndCancelledEventsAreLeftOut() {
        val meeting = event("meeting", "2026-12-31T12:00", "2026-12-31T13:00")
        assertEquals(
            listOf("meeting"),
            titles(meeting, meeting.copy(declined = true), meeting.copy(cancelled = true))
        )
    }

    /** They run from 5:30 AM to 5:30 AM in India, but belong to the day they are named after. */
    @Test
    fun allDayEventsComeFirstAndOnlyOnTheirOwnDay() = assertEquals(
        listOf("trip", "today", "noon"),
        titles(
            event("noon", "2026-12-31T12:00", "2026-12-31T13:00"),
            allDay("yesterday", "2026-12-30", "2026-12-31"),
            allDay("trip", "2026-12-30", "2027-01-02"),
            allDay("today", "2026-12-31", "2027-01-01"),
            allDay("tomorrow", "2027-01-01", "2027-01-02"),
        )
    )
}
