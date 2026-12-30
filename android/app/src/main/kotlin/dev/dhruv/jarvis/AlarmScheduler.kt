package dev.dhruv.jarvis

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.util.Date

/** Sets and cancels the one JARVIS alarm. */
object AlarmScheduler {

    fun canSchedule(context: Context): Boolean =
        Build.VERSION.SDK_INT < 31 || alarmManager(context).canScheduleExactAlarms()

    /**
     * Replaces any alarm already set. Without sentences, the alarm gets today's news and reads it.
     * Throws SecurityException if exact alarms aren't allowed.
     */
    fun schedule(context: Context, delayMs: Long, sentences: List<String>?) {
        if (!canSchedule(context)) throw SecurityException("Exact alarms are not allowed")
        val at = System.currentTimeMillis() + delayMs
        val openApp = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val fire = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, AlarmReceiver::class.java)
                .putExtra(JarvisSessionService.EXTRA_SCHEDULED_AT, at)
                .putStringArrayListExtra(
                    JarvisSessionService.EXTRA_SENTENCES, sentences?.let { ArrayList(it) }
                ),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        alarmManager(context).setAlarmClock(AlarmManager.AlarmClockInfo(at, openApp), fire)
        AlarmRecord(context).alarmSet(at)
        Log.i(TAG, "Alarm set for ${Date(at)}")
    }

    fun cancel(context: Context) {
        PendingIntent.getBroadcast(
            context, 0, Intent(context, AlarmReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        )?.let {
            alarmManager(context).cancel(it)
            it.cancel()
        }
        AlarmRecord(context).alarmCancelled()
        Log.i(TAG, "Alarm cancelled")
    }

    private fun alarmManager(context: Context) = context.getSystemService(AlarmManager::class.java)
}
