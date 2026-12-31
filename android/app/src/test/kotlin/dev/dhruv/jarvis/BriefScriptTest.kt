package dev.dhruv.jarvis

import java.io.File
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BriefScriptTest {

    @get:Rule
    val folder = TemporaryFolder()

    private fun load(utterances: String, date: String = "${LocalDate.now(INDIA)}"): List<ScriptLine> {
        File(folder.root, "brief").mkdirs()
        File(folder.root, "brief/script.json")
            .writeText("""{"version":1,"date":"$date","generated_at":"","utterances":[$utterances]}""")
        return BriefScript.load(folder.root)
    }

    @Test
    fun readsStoryNumbers() = assertEquals(
        listOf(ScriptLine("Intro", "Tech"), ScriptLine("Title", "Tech", 1)),
        load("""{"section":"Tech","text":"Intro"},{"section":"Tech","text":"Title","story":1}""")
    )

    @Test
    fun aScriptFromBeforeStoryNumbersStillPlays() = assertEquals(
        listOf(ScriptLine("Title", "Tech")), load("""{"section":"Tech","text":"Title"}""")
    )

    @Test
    fun anotherDayOrADamagedFileIsRefused() {
        assertThrows(BriefScript.Unusable::class.java) { load("", date = "2026-01-01") }
        assertThrows(BriefScript.Unusable::class.java) { load("""{"section":"Tech"}""") }
        assertThrows(BriefScript.Unusable::class.java) { BriefScript.load(folder.root, "day.json") }
    }
}
