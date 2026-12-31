package dev.dhruv.jarvis

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StoryMovesTest {

    private val lines = listOf(
        ScriptLine("Hello", "Greeting"), // 0
        ScriptLine("Tech. 2 stories.", "Tech"), // 1
        ScriptLine("First title", "Tech", 1), // 2
        ScriptLine("First summary", "Tech", 1), // 3
        ScriptLine("Second title", "Tech", 2), // 4
        ScriptLine("Money. 1 story.", "Money"), // 5
        ScriptLine("Third title", "Money", 3), // 6
        ScriptLine("The weather", "My day"), // 7
        ScriptLine("The events", "My day"), // 8
        ScriptLine("Bye", "Closing"), // 9
    )

    /** What an older JARVIS saved. */
    private val old = lines.map { it.copy(story = null) }

    @Test
    fun nextGoesPastTheCurrentStory() {
        assertEquals(
            listOf(1, 2, 4, 4, 5, 6, 7, 9, 9, null), lines.indices.map { lines.nextFrom(it) }
        )
        assertNull(lines.nextFrom(10))
    }

    @Test
    fun repeatGoesToTheStartOfTheCurrentStory() = assertEquals(
        listOf(0, 1, 2, 2, 4, 5, 6, 7, 7, 9), lines.indices.map { lines.repeatFrom(it) }
    )

    @Test
    fun aScriptWithoutStoryNumbersMovesBySection() {
        assertEquals(5, old.nextFrom(2))
        assertEquals(1, old.repeatFrom(4))
    }

    @Test
    fun sectionsAreFoundByName() {
        assertEquals(5, lines.startOf("Money"))
        assertNull(lines.startOf("Sport"))
        assertNull(lines.startOf(null))
    }

    /** The test alarm brings its own sentences, without sections. */
    @Test
    fun plainSentencesHaveNothingNext() {
        val plain = listOf(ScriptLine("One"), ScriptLine("Two"))
        assertNull(plain.nextFrom(0))
        assertEquals(0, plain.repeatFrom(1))
    }
}
