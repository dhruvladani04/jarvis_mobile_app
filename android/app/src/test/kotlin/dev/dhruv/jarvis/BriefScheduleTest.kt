package dev.dhruv.jarvis

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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

    @Test fun `test schedule follows the same rules, faster`() {
        val test = DayChecks(at("16:02"), Duration.ofMinutes(1))
        assertEquals(at("16:03"), test.nextAfter(at("16:02")))
        assertEquals(CheckAction.READ_ALOUD, test.decide(at("16:04"), News.UP))
        assertNull(test.nextAfter(test.last))
        assertEquals(CheckAction.NOTIFY, test.copy(neverAloud = true).decide(at("16:02"), News.UP))
    }
}
