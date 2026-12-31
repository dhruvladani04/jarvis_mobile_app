package dev.dhruv.jarvis

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log

/** The phone settings JARVIS needs: whether they are right, and the page to change each one. */
class PhoneSetup(private val activity: Activity) {

    private val notifications = activity.getSystemService(NotificationManager::class.java)
    private val appUri = Uri.parse("package:${activity.packageName}")

    fun status(): Map<String, Any?> = mapOf(
        "notificationsAllowed" to notifications.areNotificationsEnabled(),
        "exactAlarmsAllowed" to AlarmScheduler.canSchedule(activity),
        "fullScreenAllowed" to
            (Build.VERSION.SDK_INT < 34 || notifications.canUseFullScreenIntent()),
        "batteryAllowed" to activity.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(activity.packageName),
        "voiceChosen" to (VoiceStore(activity).chosen != null),
        "calendarAllowed" to CalendarReader.isAllowed(activity),
        "isOnePlus" to Build.MANUFACTURER.equals("OnePlus", ignoreCase = true),
    ) + SetupStore(activity).ticks()

    /** Shows the system dialog, or the settings page once Android stops showing the dialog. */
    fun requestNotifications() {
        val record = AlarmRecord(activity)
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT >= 33 && (!record.askedForNotifications ||
                activity.shouldShowRequestPermissionRationale(permission))
        ) {
            record.askedForNotifications = true
            activity.requestPermissions(arrayOf(permission), 1)
        } else {
            openPage(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            )
        }
    }

    /** Shows the system dialog, or the app's own page once Android stops showing the dialog. */
    fun requestCalendar() {
        val store = SetupStore(activity)
        val permission = Manifest.permission.READ_CALENDAR
        if (!store.askedForCalendar || activity.shouldShowRequestPermissionRationale(permission)) {
            store.askedForCalendar = true
            activity.requestPermissions(arrayOf(permission), 2)
        } else {
            openPage(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, appUri))
        }
    }

    /** Only needed on Android 12. Later versions always allow it for alarm clock apps. */
    fun openExactAlarms() {
        if (Build.VERSION.SDK_INT >= 31) {
            openPage(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, appUri))
        }
    }

    fun openFullScreen() {
        if (Build.VERSION.SDK_INT >= 34) {
            openPage(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, appUri))
        }
    }

    fun openBattery() = openPage(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))

    /** Not every phone has every page, so this falls back to the app's own page. */
    private fun openPage(page: Intent) = try {
        activity.startActivity(page)
    } catch (e: RuntimeException) { // Missing, or not open to other apps.
        Log.w(TAG, "No settings page for ${page.action}")
        activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, appUri))
    }
}
