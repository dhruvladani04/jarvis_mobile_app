package dev.dhruv.jarvis

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.time.Instant

/** Sets the schedule's next check, then hands the alarm to the session service. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.i(TAG, "Alarm received")
        // Checks bring their own action. The test alarm has none.
        val action = intent.action ?: JarvisSessionService.ACTION_START
        val isTest = action == JarvisSessionService.ACTION_TEST_CHECK
        val isCheck = isTest || action == JarvisSessionService.ACTION_CHECK
        val now = Instant.now()
        val planned = Instant.ofEpochMilli(
            intent.getLongExtra(JarvisSessionService.EXTRA_SCHEDULED_AT, now.toEpochMilli())
        )
        // The service does this too, but if it can't start, the schedule must still go on.
        if (isCheck) {
            try {
                ScheduleStore.of(context, isTest).setNextAlarm(maxOf(now, planned))
            } catch (e: SecurityException) {
                Log.e(TAG, "The next check can't be set", e)
            }
        }
        try {
            context.startForegroundService(
                Intent(context, JarvisSessionService::class.java)
                    .setAction(action).putExtras(intent)
            )
        } catch (e: IllegalStateException) { // ForegroundServiceStartNotAllowedException
            Log.e(TAG, "Android didn't let the service start", e)
            val result = "Android didn't let JARVIS start"
            if (isCheck) {
                CheckLog(context).apply {
                    fired(planned, now, isTest)
                    result(planned, isTest, result)
                }
            } else {
                AlarmRecord(context).apply {
                    alarmFired(now.toEpochMilli(), now.toEpochMilli() - planned.toEpochMilli())
                    lastResult = result
                }
            }
        }
    }
}
