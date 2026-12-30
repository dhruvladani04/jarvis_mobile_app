package dev.dhruv.jarvis

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BriefScheduleTest {
    private val today = LocalDate.of(2026, 12, 30) // A Wednesday.
    private val tomorrow = today.plusDays(1)
    private val schedule = BriefSchedule(LocalTime.of(9, 30), DayOfWeek.entries.toSet())
    private val checks = schedule.checksOn(today)

    private fun at(time: String, date: LocalDate = today): Instant =
        date.atTime(LocalTime.parse(time)).atZone(INDIA).toInstant()

    private fun next(time: String, doneOn: LocalDate? = null) =
        schedule.nextAfter(at(time), doneOn)

    @Test fun `news up at 9_30 is read aloud`() =
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("09:30"), News.UP))

    @Test fun `news not up at 9_30 is said once, then checked every 15 minutes in silence`() {
        assertEquals(CheckAction.SAY_NOT_YET, checks.decide(at("09:30"), News.NOT_YET))
        assertEquals(at("09:45"), next("09:30"))
        var check = at("09:45")
        repeat(18) {
            assertEquals(CheckAction.STAY_SILENT, checks.decide(check, News.NOT_YET))
            check += Duration.ofMinutes(15)
        }
    }

    @Test fun `news found up to 10_30 is read aloud, and only announced later`() {
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("09:45"), News.UP))
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("10:30"), News.UP))
        assertEquals(CheckAction.NOTIFY, checks.decide(at("10:45"), News.UP))
        assertEquals(CheckAction.NOTIFY, checks.decide(at("14:00"), News.UP))
    }

    @Test fun `2 PM is the last check, and it is silent`() {
        assertEquals(at("14:00"), next("13:45"))
        assertEquals(CheckAction.STAY_SILENT, checks.decide(at("14:00"), News.NOT_YET))
        assertEquals(at("09:30", tomorrow), next("14:00"))
    }

    @Test fun `no internet is said at 9_30 only, and later news is still read`() {
        assertEquals(CheckAction.SAY_UNREACHABLE, checks.decide(at("09:30"), News.UNREACHABLE))
        assertEquals(CheckAction.STAY_SILENT, checks.decide(at("09:45"), News.UNREACHABLE))
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("10:00"), News.UP))
    }

    @Test fun `restart at 11_07 continues at 11_15`() = assertEquals(at("11:15"), next("11:07"))

    @Test fun `restart at 8 PM waits for tomorrow`() =
        assertEquals(at("09:30", tomorrow), next("20:00"))

    @Test fun `restart at 7 AM waits for 9_30 today`() = assertEquals(at("09:30"), next("07:00"))

    @Test fun `already played today means tomorrow`() {
        assertEquals(at("09:30", tomorrow), next("09:31", doneOn = today))
        assertEquals(at("09:30", tomorrow), next("11:07", doneOn = today))
        assertEquals(at("09:45"), next("09:31", doneOn = today.minusDays(1)))
    }

    @Test fun `a late alarm skips the checks it missed`() =
        assertEquals(at("10:00"), schedule.nextAfter(at("09:45") + Duration.ofSeconds(4), null))

    @Test fun `an alarm that comes after the day is over is recognised`() {
        assertFalse(checks.isOver(at("14:00") + Duration.ofMinutes(2)))
        assertTrue(checks.isOver(at("20:00")))
        assertTrue(checks.isOver(at("09:30", tomorrow)))
    }

    @Test fun `only the chosen days get checks`() {
        val weekends = schedule.copy(days = setOf(DayOfWeek.SATURDAY, DayOfWeek.SUNDAY))
        assertEquals(at("09:30", LocalDate.of(2027, 1, 2)), weekends.nextAfter(at("08:00"), null))
        val sameDay = schedule.copy(days = setOf(DayOfWeek.WEDNESDAY))
        assertEquals(at("09:30", today.plusDays(7)), sameDay.nextAfter(at("15:00"), today))
        assertNull(schedule.copy(days = emptySet()).nextAfter(at("08:00"), null))
    }

    @Test fun `first check at 7 AM moves the limits along`() {
        val early = schedule.copy(firstCheck = LocalTime.of(7, 0))
        val checks = early.checksOn(today)
        assertEquals(at("08:00"), checks.aloudUntil)
        assertEquals(at("11:30"), checks.last)
        assertEquals(CheckAction.SAY_NOT_YET, checks.decide(at("07:00"), News.NOT_YET))
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("08:00"), News.UP))
        assertEquals(CheckAction.NOTIFY, checks.decide(at("08:15"), News.UP))
        assertEquals(at("07:00", tomorrow), early.nextAfter(at("11:30"), null))
    }

    @Test fun `first check at 6 PM still ends on the same day`() {
        val late = schedule.copy(firstCheck = LocalTime.of(18, 0))
        val checks = late.checksOn(today)
        assertNull(late.problem)
        assertEquals(at("19:00"), checks.aloudUntil)
        assertEquals(at("22:30"), checks.last)
        assertEquals(CheckAction.READ_ALOUD, checks.decide(at("19:00"), News.UP))
        assertEquals(CheckAction.NOTIFY, checks.decide(at("22:30"), News.UP))
        assertEquals(at("18:00", tomorrow), late.nextAfter(at("22:30"), null))
    }

    @Test fun `only times from 5 AM to 6 PM and at least one day are allowed`() {
        fun problem(time: String) = schedule.copy(firstCheck = LocalTime.parse(time)).problem
        assertNull(problem("05:00"))
        assertNotNull(problem("04:59"))
        assertNotNull(problem("18:01"))
        assertNotNull(schedule.copy(days = emptySet()).problem)
    }

    @Test fun `without a saved time or days it's 9_30 every day`() =
        assertEquals(schedule, BriefSchedule())

    @Test fun `weekdays only, on a Friday evening, waits for Monday`() {
        val weekdays = schedule.copy(
            days = DayOfWeek.entries.toSet() - setOf(DayOfWeek.SATURDAY, DayOfWeek.SUNDAY)
        )
        val friday = LocalDate.of(2027, 1, 1)
        val monday = LocalDate.of(2027, 1, 4)
        assertEquals(at("09:30", monday), weekdays.nextAfter(at("19:00", friday), friday))
        assertEquals(at("09:30", monday), weekdays.nextAfter(at("19:00", friday), null))
    }

    @Test fun `a new time on a day that already played starts the next day`() {
        val later = schedule.copy(firstCheck = LocalTime.of(16, 0))
        assertEquals(at("16:00", tomorrow), later.nextAfter(at("12:00"), today))
        assertEquals(at("16:00"), later.nextAfter(at("12:00"), today.minusDays(1)))
    }

    @Test fun `test schedule follows the same rules, faster`() {
        val test = DayChecks(at("16:02"), Duration.ofMinutes(1))
        assertEquals(at("16:03"), test.nextAfter(at("16:02")))
        assertEquals(CheckAction.READ_ALOUD, test.decide(at("16:04"), News.UP))
        assertNull(test.nextAfter(test.last))
        assertEquals(CheckAction.NOTIFY, test.copy(neverAloud = true).decide(at("16:02"), News.UP))
    }
}
