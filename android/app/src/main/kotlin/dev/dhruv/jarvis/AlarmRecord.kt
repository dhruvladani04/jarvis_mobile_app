package dev.dhruv.jarvis

import android.content.Context

/** What the app remembers about the alarm and the last brief, so the screen can show it even without a cable. */
class AlarmRecord(context: Context) {
    private val prefs = context.getSharedPreferences("alarm_record", Context.MODE_PRIVATE)

    /** When the pending alarm should fire (epoch ms), or null if none is set. */
    val scheduledAt: Long? get() = long("scheduledAt")
    val lastFiredAt: Long? get() = long("lastFiredAt")
    val lastLateMs: Long? get() = long("lastLateMs")

    var lastResult: String?
        get() = prefs.getString("lastResult", null)
        set(value) = prefs.edit().putString("lastResult", value).apply()

    /** How the last Play now session ended. */
    var lastBriefResult: String?
        get() = prefs.getString("lastBriefResult", null)
        set(value) = prefs.edit().putString("lastBriefResult", value).apply()

    var askedForNotifications: Boolean
        get() = prefs.getBoolean("askedForNotifications", false)
        set(value) = prefs.edit().putBoolean("askedForNotifications", value).apply()

    fun alarmSet(at: Long) = prefs.edit().putLong("scheduledAt", at).apply()

    fun alarmCancelled() = prefs.edit().remove("scheduledAt").apply()

    fun alarmFired(firedAt: Long, lateMs: Long) = prefs.edit()
        .remove("scheduledAt")
        .putLong("lastFiredAt", firedAt)
        .putLong("lastLateMs", lateMs)
        .apply()

    private fun long(key: String): Long? =
        if (prefs.contains(key)) prefs.getLong(key, 0) else null
}
