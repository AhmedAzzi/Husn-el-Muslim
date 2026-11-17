package com.ahmed.hisnelmuslim

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

/**
 * Manifest-declared unlock detector for the Khatma overlay.
 *
 * Why this exists: [ScreenUnlockReceiver] is dynamically registered from
 * MainActivity/PrayerTimeService, so it dies with the app process (swipe-kill,
 * force-stop recovery, OEM kill, reboot before app open) and the overlay
 * silently stops appearing. SCREEN_ON/OFF cannot be manifest-declared, but
 * USER_PRESENT + BOOT_COMPLETED can: the system will start our (stopped, not
 * force-stopped) process to deliver them, letting [UnlockGate.onUserPresent]
 * draw the cached ayah card even when the app was never opened.
 *
 * Battery cost is nil: this fires only on genuine unlocks / boot, holds a
 * ≤15s wake lock, and does no polling. After a user force-stop, Android
 * withholds ALL manifest broadcasts until the user opens the app once — an
 * OS limitation (documented), not a bug: the first manual open re-arms via
 * MainActivity.register + the overlay cache re-sync.
 */
class UnlockReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON" -> {
                // A stale consumed cycle from before the reboot must not block
                // the first unlock after it.
                try {
                    UnlockGate.resetCycle(context.applicationContext)
                } catch (e: Exception) {
                    Log.w("UnlockReceiver", "reset failed: ${e.message}")
                }
                return
            }
            Intent.ACTION_USER_PRESENT -> {
                val pending = goAsync()
                val appCtx = context.applicationContext
                OverlayThread.post {
                    var wl: PowerManager.WakeLock? = null
                    try {
                        val pm = appCtx.getSystemService(Context.POWER_SERVICE)
                            as PowerManager
                        wl = pm.newWakeLock(
                            PowerManager.PARTIAL_WAKE_LOCK, "Husn:UnlockOverlayStatic"
                        ).apply {
                            setReferenceCounted(false)
                            acquire(15_000L)
                        }
                        UnlockGate.onUserPresent(appCtx)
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
                }
            }
        }
    }
}
