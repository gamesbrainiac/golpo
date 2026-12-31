package me.nafiulis.golpo

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.os.BatteryManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Whether work that nobody waits for may run now (add-book-summaries task 4.2). Channel
 * `me.nafiulis.golpo/quiet_work`:
 *
 * - `conditions`: `{charging, unmetered}`, both booleans.
 *
 * Nothing is watched: the battery state is the last one Android sent to everybody. It needs only
 * ACCESS_NETWORK_STATE and no activity.
 */
class QuietWorkChannel private constructor(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "conditions") return result.notImplemented()
        result.success(mapOf("charging" to charging(), "unmetered" to unmetered()))
    }

    private fun charging(): Boolean {
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
        return isCharging(
            plugged = battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0),
            status = battery.getIntExtra(BatteryManager.EXTRA_STATUS, BatteryManager.BATTERY_STATUS_UNKNOWN),
        )
    }

    private fun unmetered(): Boolean {
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return false
        return try {
            connectivity.activeNetwork != null && !connectivity.isActiveNetworkMetered
        } catch (e: RuntimeException) {
            // The service refused: not known is a no.
            false
        }
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/quiet_work"

        /**
         * Full, or held at 80 percent by the battery protection, counts as charging: the device is on
         * the charger all night. A charger too weak to stop the battery from draining does not.
         */
        fun isCharging(plugged: Int, status: Int): Boolean =
            plugged != 0 && status != BatteryManager.BATTERY_STATUS_DISCHARGING

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(QuietWorkChannel(context))
        }
    }
}
