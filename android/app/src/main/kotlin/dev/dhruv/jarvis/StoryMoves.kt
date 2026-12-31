package dev.dhruv.jarvis

/**
 * One sentence to speak. Sentences about the same news story share its number. Outside a story, and
 * in a script saved by an older JARVIS, there is none.
 *
 * No Android code in this file, so all of it can be unit tested.
 */
data class ScriptLine(val text: String, val section: String = "", val story: Int? = null)

/**
 * Where "next" goes from [index]: past the current story, or past the introduction of a section.
 * Without story numbers it goes to the next section. Null if nothing is left.
 */
fun List<ScriptLine>.nextFrom(index: Int): Int? {
    val here = getOrNull(index) ?: return null
    return (index + 1..lastIndex).firstOrNull {
        if (here.story != null) this[it].story != here.story
        else this[it].story != null || this[it].section != here.section
    }
}

/** Where "repeat" goes from [index]: the start of the same story, or of the part around it. */
fun List<ScriptLine>.repeatFrom(index: Int): Int {
    val here = getOrNull(index) ?: return index
    return (index downTo 0)
        .takeWhile { this[it].story == here.story && this[it].section == here.section }
        .last()
}

fun List<ScriptLine>.startOf(section: String?): Int? =
    indexOfFirst { it.section == section }.takeIf { it >= 0 }
