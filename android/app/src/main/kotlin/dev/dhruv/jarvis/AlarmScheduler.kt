package dev.dhruv.jarvis

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.time.Instant
import java.util.Date

/** Sets and cancels the test alarm, and the next check of each schedule. */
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
        val fire = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, AlarmReceiver::class.java)
                .putExtra(JarvisSessionService.EXTRA_SCHEDULED_AT, at)
                .putStringArrayListExtra(
                    JarvisSessionService.EXTRA_SENTENCES, sentences?.let { ArrayList(it) }
                ),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        alarmManager(context).setAlarmClock(AlarmManager.AlarmClockInfo(at, openApp(context)), fire)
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

    /** Replaces the schedule's previous check. Throws SecurityException if it isn't allowed. */
    fun setCheck(context: Context, at: Instant, isTest: Boolean) {
        if (!canSchedule(context)) throw SecurityException("Exact alarms are not allowed")
        val fire = PendingIntent.getBroadcast(
            context, 0,
            checkIntent(context, isTest)
                .putExtra(JarvisSessionService.EXTRA_SCHEDULED_AT, at.toEpochMilli()),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        alarmManager(context).setAlarmClock(
            AlarmManager.AlarmClockInfo(at.toEpochMilli(), openApp(context)), fire
        )
    }

    fun cancelCheck(context: Context, isTest: Boolean) {
        existingCheck(context, isTest)?.let {
            alarmManager(context).cancel(it)
            it.cancel()
        }
    }

    fun isCheckSet(context: Context, isTest: Boolean) = existingCheck(context, isTest) != null

    private fun existingCheck(context: Context, isTest: Boolean): PendingIntent? =
        PendingIntent.getBroadcast(
            context, 0, checkIntent(context, isTest),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        )

    /** The different actions keep the two schedules' alarms apart. */
    private fun checkIntent(context: Context, isTest: Boolean) =
        Intent(context, AlarmReceiver::class.java).setAction(
            if (isTest) JarvisSessionService.ACTION_TEST_CHECK else JarvisSessionService.ACTION_CHECK
        )

    private fun openApp(context: Context) = PendingIntent.getActivity(
        context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
    )

    private fun alarmManager(context: Context) = context.getSystemService(AlarmManager::class.java)
}
