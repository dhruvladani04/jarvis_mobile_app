package dev.dhruv.jarvis

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The channel calls that the day briefing needs, in the app and in the background brief alike. */
object DayCalls {
    /** False if the call is about something else. */
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "getCity" -> result.success(CityStore(context).city)
            "getTodaysEvents" -> CalendarReader.read(context, result::success)
            else -> return false
        }
        return true
    }
}
