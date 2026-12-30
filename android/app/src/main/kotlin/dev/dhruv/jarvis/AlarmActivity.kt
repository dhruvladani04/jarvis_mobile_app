package dev.dhruv.jarvis

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import dev.dhruv.jarvis.JarvisSessionService.State

/**
 * Shows the brief over the lock screen while it is read aloud. It only follows the session: the
 * brief plays the same without it. It never unlocks the phone.
 */
class AlarmActivity : Activity() {

    private val follow: () -> Unit = ::update

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The brief runs in the same process, so a mistake here must not take it down.
        try {
            showOverLockScreen()
            setContentView(R.layout.alarm)
            findViewById<Button>(R.id.toggle).setOnClickListener {
                press(
                    if (JarvisSessionService.state == State.PAUSED) JarvisSessionService.ACTION_RESUME
                    else JarvisSessionService.ACTION_PAUSE
                )
            }
            findViewById<Button>(R.id.stop).setOnClickListener {
                press(JarvisSessionService.ACTION_STOP)
            }
            // Until it's destroyed, so it also closes while the screen is off.
            JarvisSessionService.onChange = follow
            update()
            Log.i(TAG, "Alarm screen shown")
        } catch (e: RuntimeException) {
            Log.e(TAG, "The alarm screen failed", e)
            finish()
        }
    }

    override fun onDestroy() {
        // A newer alarm screen may already follow the session.
        if (JarvisSessionService.onChange === follow) JarvisSessionService.onChange = null
        super.onDestroy()
    }

    private fun showOverLockScreen() {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
    }

    private fun update() {
        val paused = JarvisSessionService.state == State.PAUSED
        if (!paused && JarvisSessionService.state != State.SPEAKING) return finish()
        findViewById<TextView>(R.id.section).text = JarvisSessionService.section
        findViewById<Button>(R.id.toggle).text = if (paused) "Resume" else "Pause"
    }

    /** The same as the button on the notification. */
    private fun press(action: String) {
        startService(Intent(this, JarvisSessionService::class.java).setAction(action))
    }
}
