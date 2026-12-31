package dev.dhruv.jarvis

import android.content.Context

/** The city chosen for the weather, or null. */
class CityStore(context: Context) {
    private val prefs = context.getSharedPreferences("city", Context.MODE_PRIVATE)

    /** With a name, a latitude and a longitude, as Dart sent them. */
    var city: Map<String, String>?
        get() {
            return KEYS.associateWith { prefs.getString(it, null) ?: return null }
        }
        set(value) = prefs.edit().clear()
            .apply { value?.forEach { (key, text) -> putString(key, text) } }
            .apply()

    private companion object {
        val KEYS = listOf("name", "latitude", "longitude")
    }
}
