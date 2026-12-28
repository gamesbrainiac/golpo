package me.nafiulis.golpo

import android.content.Context
import android.net.wifi.WifiManager

/**
 * [CastWifi] with Android's Wi-Fi lock (add-playback task 7.27, design decision 23). It needs only
 * WAKE_LOCK, which playback has already. The CPU is not kept awake here: the foreground service of
 * playback holds a wake lock for as long as the book plays, on a speaker too.
 *
 * The mode is the only one that works with the screen off. From Android 14 the system may treat it as
 * the low latency mode, which does nothing while the screen is off; there is no other one to ask for.
 *
 * Android releases the lock when the process dies.
 */
class WifiLockHold(context: Context) : CastWifi {
    private val lock: WifiManager.WifiLock? by lazy {
        @Suppress("DEPRECATION")
        context.applicationContext.getSystemService(WifiManager::class.java)
            ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "golpo:cast")
            ?.apply { setReferenceCounted(false) }
    }

    override fun keep() {
        lock?.acquire()
    }

    override fun letGo() {
        lock?.takeIf { it.isHeld }?.release()
    }
}
