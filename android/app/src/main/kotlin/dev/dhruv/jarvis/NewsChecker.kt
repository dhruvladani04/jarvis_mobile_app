package dev.dhruv.jarvis

import android.os.Handler
import android.os.Looper
import android.util.JsonReader
import android.util.Log
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate
import kotlin.concurrent.thread

/**
 * Finds out whether today's news is up, reading only the date in the news file. The addresses are
 * the same as in digest_client.dart. [done] is called once on the main thread, and never after
 * [cancel].
 */
class NewsChecker(private val done: (News) -> Unit) {

    private companion object {
        val ADDRESSES = listOf(
            "https://raw.githubusercontent.com/dhruvladani04/news-digest/main/data/latest.json",
            "https://dhruv-daily-news-digest.netlify.app/data/latest.json",
        )
        const val TIMEOUT_MS = 10_000
        const val LIMIT_MS = 60_000L

        /** A phone that was just asleep can need a few seconds to get its connection back. */
        const val ATTEMPTS = 3
        const val WAIT_MS = 5_000L
    }

    private val handler = Handler(Looper.getMainLooper())
    @Volatile private var finished = false

    fun start() {
        handler.postDelayed({ finish(News.UNREACHABLE) }, LIMIT_MS)
        thread(name = "NewsChecker") {
            val news = check()
            handler.post { finish(news) }
        }
    }

    fun cancel() {
        finished = true
        handler.removeCallbacksAndMessages(null)
    }

    private fun finish(news: News) {
        if (finished) return
        cancel()
        done(news)
    }

    private fun check(): News {
        repeat(ATTEMPTS) { attempt ->
            if (attempt > 0) Thread.sleep(WAIT_MS)
            for (address in ADDRESSES) {
                if (finished) return News.UNREACHABLE
                try {
                    val date = readDate(address)
                    Log.i(TAG, "News file is from $date")
                    return if (date == LocalDate.now(INDIA).toString()) News.UP else News.NOT_YET
                } catch (e: IOException) {
                    Log.w(TAG, "News check failed: $e")
                } catch (e: IllegalStateException) { // JSON, but not the news file.
                    Log.w(TAG, "News check failed: $e")
                }
            }
        }
        return News.UNREACHABLE
    }

    private fun readDate(address: String): String {
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = TIMEOUT_MS
            connection.readTimeout = TIMEOUT_MS
            connection.useCaches = false
            if (connection.responseCode != 200) throw IOException("HTTP ${connection.responseCode}")
            val json = JsonReader(connection.inputStream.reader())
            json.beginObject()
            while (json.hasNext()) {
                if (json.nextName() == "date") return json.nextString()
                json.skipValue()
            }
            throw IOException("No date in the news file")
        } finally {
            connection.disconnect()
        }
    }
}
