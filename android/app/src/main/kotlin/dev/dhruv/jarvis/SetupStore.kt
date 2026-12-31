package dev.dhruv.jarvis

import android.content.Context

/** What you told the phone setup: that you saw it, and the steps only you can check. */
class SetupStore(context: Context) {
    private val prefs = context.getSharedPreferences("setup", Context.MODE_PRIVATE)

    fun ticks(): Map<String, Boolean> =
        listOf("setupSeen", "onePlusBattery", "onePlusRecents")
            .associateWith { prefs.getBoolean(it, false) }

    var askedForCalendar: Boolean
        get() = prefs.getBoolean("askedForCalendar", false)
        set(value) = prefs.edit().putBoolean("askedForCalendar", value).apply()

    fun tick(name: String, on: Boolean) = prefs.edit().putBoolean(name, on).apply()
}
