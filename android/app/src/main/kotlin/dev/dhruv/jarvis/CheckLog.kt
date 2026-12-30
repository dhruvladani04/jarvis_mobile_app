package dev.dhruv.jarvis

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.time.Duration
import java.time.Instant
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** When each check was planned and fired, and what came of it. Never holds any news text. */
class CheckLog(context: Context) {

    private companion object {
        val KEEP: Duration = Duration.ofDays(14)
    }

    private val file = AtomicFile(File(context.filesDir, "checks.json"))

    /** The log for the screen, newest first. */
    fun entries(): List<Map<String, Any?>> = read().asReversed().map { entry ->
        entry.keys().asSequence().associateWith { entry.get(it) }
    }

    fun lastResult(): String? =
        read().lastOrNull { !it.getBoolean("test") }?.getString("result")

    fun fired(planned: Instant, fired: Instant, isTest: Boolean) {
        val oldest = fired.minus(KEEP).toEpochMilli()
        write(
            read().filter { it.getLong("planned") >= oldest } + JSONObject()
                .put("planned", planned.toEpochMilli())
                .put("fired", fired.toEpochMilli())
                .put("test", isTest)
                .put("result", "Started, not finished")
        )
    }

    fun result(planned: Instant, isTest: Boolean, result: String) =
        change(planned, isTest) { put("result", result) }

    fun played(planned: Instant, isTest: Boolean, at: Instant) =
        change(planned, isTest) { put("played", at.toEpochMilli()) }

    private fun change(planned: Instant, isTest: Boolean, block: JSONObject.() -> Unit) {
        val entries = read()
        entries.lastOrNull {
            it.getLong("planned") == planned.toEpochMilli() && it.getBoolean("test") == isTest
        }?.block() ?: return
        write(entries)
    }

    private fun read(): List<JSONObject> = try {
        val json = JSONArray(String(file.readFully()))
        List(json.length()) { json.getJSONObject(it) }
    } catch (e: IOException) {
        emptyList() // Nothing logged yet.
    } catch (e: JSONException) {
        emptyList()
    }

    private fun write(entries: List<JSONObject>) {
        var stream: FileOutputStream? = null
        try {
            stream = file.startWrite()
            stream.write(JSONArray(entries).toString().toByteArray())
            file.finishWrite(stream)
        } catch (e: IOException) {
            file.failWrite(stream) // A full phone must not stop the brief.
        }
    }
}
