package dev.dhruv.jarvis

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/** Hands the alarm to the session service at once, and does nothing else. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.i(TAG, "Alarm received")
        // Checks bring their own action. The test alarm has none.
        val action = intent.action ?: JarvisSessionService.ACTION_START
        context.startForegroundService(
            Intent(context, JarvisSessionService::class.java).setAction(action).putExtras(intent)
        )
    }
}
