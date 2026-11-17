package com.ahmed.hisnelmuslim

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat

/**
 * Battery-efficient repost of the persistent prayer countdown.
 *
 * Why this exists: the countdown text used to be driven by a 1-second
 * Handler loop inside [PrayerTimeService]. That loop lives in the app
 * process, so Doze, screen-off batching, swipe-kill, OEM killers and
 * process death all froze it — and restarting the foreground service from
 * BOOT_COMPLETED is banned on Android 12+ (background FGS start).
 *
 * The countdown itself now ticks in SystemUI via a [android.widget.Chronometer]
 * in the custom RemoteViews (see notification_prayer_times.xml): the base is
 * `elapsedRealtime() + remaining`, count-down mode on API 24+. No app wakeups
 * are needed for per-second accuracy.
 *
 * This poster rebuilds that notification from persisted prefs and posts it
 * with [NotificationManager.notify] — NO service start required — so it is
 * safe to call from [BootReceiver], [TimeChangeReceiver],
 * [ExactAlarmPermissionReceiver], [PrayerAlarmReceiver] and
 * [WidgetRefreshReceiver], all of which run while the app process may
 * otherwise be dead. When the app is alive, [PrayerTimeService] takes over
 * the same ID (1001) via startForeground; both paths render identically.
 */
object PrayerNotificationPoster {
    const val NOTIFICATION_ID = 1001
    const val CHANNEL_ID = "prayer_notification_channel"

    /**
     * Re-render the ongoing notification from cached prefs.
     * @return true when a notification was (re)posted.
     */
    fun refresh(context: Context): Boolean {
        try {
            val flutter = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE
            )
            // Migration-safe: persistent notification defaults ON (matches Dart).
            val persistentEnabled = try {
                flutter.getBoolean("flutter.persistentNotificationEnabled", true)
            } catch (_: Exception) {
                true
            }
            if (!persistentEnabled) return false

            val svc = context.getSharedPreferences(
                "prayer_service_prefs", Context.MODE_PRIVATE
            )
            var hijri = svc.getString("hijri_date", "") ?: ""
            var prayerInfo = svc.getString("prayer_info", "") ?: ""
            var target = svc.getLong("target_timestamp", 0L)
            val now = System.currentTimeMillis()

            // Native roll-forward mirror: if the cached target expired but a
            // next target is known and in the future, advance to it so the
            // reposted countdown is correct without waiting for Dart.
            if ((target <= 0 || now - target > 5_000L)) {
                val nextTs = svc.getLong("next_target_timestamp", 0L)
                if (nextTs > now) {
                    target = nextTs
                    prayerInfo = svc.getString("next_prayer_info", prayerInfo) ?: prayerInfo
                    // hijri stays for today; Dart corrects it on next sync.
                    try {
                        svc.edit()
                            .putLong("target_timestamp", target)
                            .putString("prayer_info", prayerInfo)
                            .putString(
                                "next_prayer_name",
                                svc.getString("next_target_prayer_name", "") ?: ""
                            )
                            .putLong("next_target_timestamp", 0L)
                            .putString("next_target_prayer_name", "")
                            .putString("next_prayer_info", "")
                            .apply()
                    } catch (_: Exception) {
                    }
                }
            }

            if (target <= 0 || prayerInfo.isEmpty()) return false
            // Fully expired with no next: nothing accurate to show.
            if (target < now - 60_000L) return false

            ensureChannel(context)
            val notification = build(context, hijri, prayerInfo, target, now)
                ?: return false
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            nm.notify(NOTIFICATION_ID, notification)
            return true
        } catch (e: Exception) {
            Log.w("PrayerNotifPoster", "refresh failed: ${e.message}")
            return false
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Prayer Time Display",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Persistent display of prayer times"
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun build(
        context: Context,
        hijri: String,
        prayerInfo: String,
        targetTs: Long,
        now: Long,
    ): Notification? {
        return try {
            val openAppIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                putExtra("screen_to_open", "prayer_times")
            }
            val openPi = PendingIntent.getActivity(
                context, 0, openAppIntent,
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                    PendingIntent.FLAG_IMMUTABLE else 0) or
                    PendingIntent.FLAG_UPDATE_CURRENT
            )
            val refreshIntent = Intent(context, RefreshGpsReceiver::class.java).apply {
                action = MainActivity.ACTION_REFRESH_GPS
            }
            val refreshPi = PendingIntent.getBroadcast(
                context, 1, refreshIntent,
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                    PendingIntent.FLAG_IMMUTABLE else 0) or
                    PendingIntent.FLAG_UPDATE_CURRENT
            )

            val diff = targetTs - now
            val collapsed = RemoteViews(
                context.packageName, R.layout.notification_prayer_times
            ).apply {
                setTextViewText(R.id.hijri_date, hijri)
                setTextViewText(R.id.prayer_info, prayerInfo)
                bindCountdown(this, diff)
                setViewVisibility(R.id.button_row, android.view.View.GONE)
            }
            val expanded = RemoteViews(
                context.packageName, R.layout.notification_prayer_times
            ).apply {
                setTextViewText(R.id.hijri_date, hijri)
                setTextViewText(R.id.prayer_info, prayerInfo)
                bindCountdown(this, diff)
                setViewVisibility(R.id.button_row, android.view.View.VISIBLE)
                setOnClickPendingIntent(R.id.open_app_button, openPi)
                setOnClickPendingIntent(R.id.refresh_gps_button, refreshPi)
            }

            val uiMode = context.resources.configuration.uiMode and
                android.content.res.Configuration.UI_MODE_NIGHT_MASK
            val titleColor =
                if (uiMode == android.content.res.Configuration.UI_MODE_NIGHT_YES)
                    0xFFFFFFFF.toInt() else 0xFF1A1A1A.toInt()
            val accentColor =
                if (uiMode == android.content.res.Configuration.UI_MODE_NIGHT_YES)
                    0xFFFFD700.toInt() else 0xFF996515.toInt()
            for (v in listOf(collapsed, expanded)) {
                v.setTextColor(R.id.hijri_date, titleColor)
                v.setTextColor(R.id.prayer_info, titleColor)
                v.setTextColor(R.id.remaining_time, accentColor)
                v.setTextColor(R.id.open_app_button, titleColor)
                v.setTextColor(R.id.refresh_gps_button, titleColor)
            }

            NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setCustomContentView(collapsed)
                .setCustomBigContentView(expanded)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setOngoing(true)
                .setShowWhen(false)
                .setOnlyAlertOnce(true)
                .setContentIntent(openPi)
                .build()
        } catch (e: Exception) {
            Log.w("PrayerNotifPoster", "build failed: ${e.message}")
            null
        }
    }

    /**
     * Bind the countdown Chronometer. SystemUI ticks it every second with
     * zero app wakeups. Static fallbacks ("الآن" / "") cover the expired
     * window and pre-API-24 (no count-down chronometer).
     */
    private fun bindCountdown(views: RemoteViews, diffMs: Long) {
        if (diffMs > 0 && Build.VERSION.SDK_INT >= 24) {
            val base = SystemClock.elapsedRealtime() + diffMs
            views.setChronometer(R.id.remaining_time, base, "  - %s", true)
            views.setChronometerCountDown(R.id.remaining_time, true)
        } else if (diffMs > -60_000L) {
            // Chronometer extends TextView, so static text still renders.
            views.setTextViewText(R.id.remaining_time, "  - الآن")
        } else {
            views.setTextViewText(R.id.remaining_time, "")
        }
    }
}
