package dev.dhruv.jarvis

import java.io.File
import java.io.IOException
import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONException
import org.json.JSONObject

/** Reads the script that Dart saves (script_store.dart). Kotlin never writes this file. */
object BriefScript {

    /** Why the script can't be read aloud, in words for the notification. */
    class Unusable(override val message: String) : Exception(message)

    private const val VERSION = 1

    /** Today's lines, in speaking order. */
    fun load(filesDir: File): List<String> {
        val file = File(filesDir, "brief/script.json")
        if (!file.exists()) throw Unusable("There is no saved news brief. Tap Play now to get one.")
        try {
            val json = JSONObject(file.readText())
            if (json.getInt("version") != VERSION) {
                throw Unusable("The saved news brief is from a different version of JARVIS.")
            }
            if (json.getString("date") != LocalDate.now(ZoneId.of("Asia/Kolkata")).toString()) {
                throw Unusable("The saved news brief isn't today's, so it wasn't played.")
            }
            val utterances = json.getJSONArray("utterances")
            return List(utterances.length()) { utterances.getJSONObject(it).getString("text") }
        } catch (e: JSONException) {
            throw Unusable("The saved news brief is damaged.")
        } catch (e: IOException) {
            throw Unusable("The saved news brief couldn't be opened.")
        }
    }
}
