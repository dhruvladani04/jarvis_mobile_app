package dev.dhruv.jarvis

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract.Attendees
import android.provider.CalendarContract.Instances
import android.util.Log
import java.time.Duration
import java.time.Instant
import kotlin.concurrent.thread

/** Reads today's events from the calendars shown on the phone. Never logs what is in them. */
object CalendarReader {

    private val COLUMNS = arrayOf(
        Instances.TITLE, Instances.BEGIN, Instances.END, Instances.ALL_DAY,
        Instances.SELF_ATTENDEE_STATUS, Instances.STATUS,
    )

    fun isAllowed(context: Context) =
        context.checkSelfPermission(Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * Gives what is left of today, as maps for Dart, or null if it can't be read. [done] is called
     * on the main thread.
     */
    fun read(context: Context, done: (List<Map<String, Any?>>?) -> Unit) {
        if (!isAllowed(context)) return done(null)
        val handler = Handler(Looper.getMainLooper())
        thread(name = "CalendarReader") {
            val events = try {
                val now = Instant.now()
                remainingToday(query(context, now), now).map {
                    mapOf(
                        "title" to it.title,
                        "time" to if (it.allDay) null else
                            it.begin.atZone(INDIA).toLocalTime().withSecond(0).withNano(0).toString(),
                        "started" to (it.begin < now),
                    )
                }
            } catch (e: RuntimeException) { // The calendar is another app, so anything can happen.
                Log.w(TAG, "The calendar can't be read: ${e.javaClass.simpleName}")
                null
            }
            handler.post { done(events) }
        }
    }

    /** A day more on both sides, because all-day events are kept in UTC. */
    private fun query(context: Context, now: Instant): List<CalendarEvent> {
        val day = Duration.ofDays(1)
        val uri = Instances.CONTENT_URI.buildUpon()
            .also { ContentUris.appendId(it, now.minus(day).toEpochMilli()) }
            .also { ContentUris.appendId(it, now.plus(day).plus(day).toEpochMilli()) }
            .build()
        val cursor = context.contentResolver
            .query(uri, COLUMNS, "${Instances.VISIBLE} = 1", null, null) ?: return emptyList()
        return cursor.use {
            generateSequence { if (it.moveToNext()) it else null }.map { row ->
                CalendarEvent(
                    title = row.getString(0).orEmpty(),
                    begin = Instant.ofEpochMilli(row.getLong(1)),
                    end = Instant.ofEpochMilli(row.getLong(2)),
                    allDay = row.getInt(3) == 1,
                    declined = row.getInt(4) == Attendees.ATTENDEE_STATUS_DECLINED,
                    // Without a status the column is 0, which means tentative.
                    cancelled = row.getInt(5) == Instances.STATUS_CANCELED,
                )
            }.toList()
        }
    }
}
