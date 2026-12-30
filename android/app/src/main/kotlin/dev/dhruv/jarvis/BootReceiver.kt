package dev.dhruv.jarvis

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.time.Instant

/** A restart clears all alarms, so this sets the next check again, and does nothing else. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        Log.i(TAG, "Phone restarted")
        try {
            ScheduleStore.morning(context).setNextAlarm(Instant.now())
        } catch (e: SecurityException) {
            Log.e(TAG, "The next check can't be set", e)
        }
        ScheduleStore.test(context).turnOff()
    }
}
