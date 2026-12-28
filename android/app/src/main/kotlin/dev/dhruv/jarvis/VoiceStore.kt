package dev.dhruv.jarvis

import android.content.Context

/** The voice chosen on the screen, or null for the phone's default voice. */
class VoiceStore(context: Context) {
    private val prefs = context.getSharedPreferences("voice", Context.MODE_PRIVATE)

    var chosen: String?
        get() = prefs.getString("chosen", null)
        set(value) = prefs.edit().putString("chosen", value).apply()
}
