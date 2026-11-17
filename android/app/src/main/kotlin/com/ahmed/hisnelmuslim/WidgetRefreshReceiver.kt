package com.ahmed.hisnelmuslim

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

/**
 * Prayer-transition tick for home-screen widgets + persistent notification.
 *
 * Fired by [AlarmScheduler.scheduleWidgetRefresh] (exact-while-idle when
 * permitted) at the next prayer timestamp. Work is minimal and Doze-safe:
 * re-render cached prefs into widgets, repost the Chronometer-based ongoing
 * notification, then chain the NEXT refresh from the cached day snapshot.
 *
 * This is what keeps countdowns accurate while the app is dead: the
 * per-second ticking is launcher/SystemUI Chronometers (zero wakeups); this
 * alarm only fires ~5-6x/day at transitions. Survives process death
 * (AlarmManager) and reboot (re-armed by BootReceiver/TimeChangeReceiver).
 */
class WidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != AlarmScheduler.ACTION_REFRESH_WIDGETS) return
        val pending = goAsync()
        val appCtx = context.applicationContext
        Thread {
            var wl: PowerManager.WakeLock? = null
            try {
                val pm = appCtx.getSystemService(Context.POWER_SERVICE) as PowerManager
                wl = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK, "Husn:WidgetRefresh"
                ).apply {
                    setReferenceCounted(false)
                    acquire(15_000L)
                }
                // 1. Advance widgets from cache (resolveNext picks the first
                // future entry, so a crossed prayer boundary moves forward).
                try {
                    PrayerWidgetData.updateAll(appCtx)
                } catch (e: Exception) {
                    Log.w("WidgetRefresh", "updateAll failed: ${e.message}")
                }
                // 2. Repost the ongoing notification (Chronometer base reset
                // to the new target; no service start needed).
                try {
                    PrayerNotificationPoster.refresh(appCtx)
                } catch (e: Exception) {
                    Log.w("WidgetRefresh", "notification refresh failed: ${e.message}")
                }
                // 3. Chain the next tick from the cached snapshot.
                try {
                    val snap = PrayerWidgetData.read(appCtx)
                    val next = PrayerWidgetData.resolveNext(
                        snap, System.currentTimeMillis()
                    )
                    if (next != null && next.ts > System.currentTimeMillis() + 10_000) {
                        AlarmScheduler.scheduleWidgetRefresh(appCtx, next.ts)
                    } else {
                        // No future entry (end of cached day): retry in 30 min
                        // so a midnight rollover still recovers even if Dart
                        // never synced a fresh day.
                        AlarmScheduler.scheduleWidgetRefresh(
                            appCtx, System.currentTimeMillis() + 30 * 60_000L
                        )
                    }
                } catch (e: Exception) {
                    Log.w("WidgetRefresh", "chain failed: ${e.message}")
                }
            } catch (_: Exception) {
            } finally {
                try {
                    if (wl?.isHeld == true) wl?.release()
                } catch (_: Exception) {
                }
                try {
                    pending.finish()
                } catch (_: Exception) {
                }
            }
        }.start()
    }
}
