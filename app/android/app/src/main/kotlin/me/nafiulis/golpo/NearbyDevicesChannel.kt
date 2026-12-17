package me.nafiulis.golpo

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The Android 12 "Nearby devices" permission for the "Play on" picker (task
 * 7.21). Channel `me.nafiulis.golpo/nearby_devices_permission`:
 *
 * - `status`: `granted`, `denied`, `deniedForGood` or `notRequired` (before
 *   API 31). It never prompts.
 * - `request`: shows the system prompt and answers with the status after it.
 *   It never runs without a call from Dart: nothing asks at launch.
 * - `openSettings`: opens this app's page in the system settings; answers
 *   true when it opened.
 *
 * The permissions are BLUETOOTH_CONNECT and BLUETOOTH_SCAN (declared
 * `neverForLocation`): since API 34 an app sees the built-in and Bluetooth
 * system routes of MediaRouter2, and so can move audio to them, only with
 * both (or MODIFY_AUDIO_ROUTING, which apps do not get). Both sit in the
 * one "Nearby devices" group, so the user answers one prompt.
 *
 * "Denied for good" has no direct API: it is a refusal after Golpo asked at
 * least once (remembered in preferences) while the system no longer offers
 * a rationale, which is when its prompt stops appearing.
 *
 * MainActivity forwards [onRequestPermissionsResult] here: the one hook.
 * It registers this handler while attached to the engine; otherwise the
 * engine answers `unavailable` ([GolpoApplication], PLY-606).
 */
class NearbyDevicesChannel private constructor(private val activity: Activity) :
    MethodChannel.MethodCallHandler {
    private val prefs = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "request" -> request(result)
            "openSettings" -> result.success(openSettings())
            else -> result.notImplemented()
        }
    }

    private fun status(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return "notRequired"
        if (PERMISSIONS.all { granted(it) }) return "granted"
        val asked = prefs.getBoolean(KEY_ASKED, false)
        val canAskAgain = PERMISSIONS.any { activity.shouldShowRequestPermissionRationale(it) }
        return if (asked && !canAskAgain) "deniedForGood" else "denied"
    }

    private fun granted(permission: String) =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun request(result: MethodChannel.Result) {
        val now = status()
        if (now != "denied") {
            result.success(now)
            return
        }
        if (pending != null) {
            result.error("busy", "A permission request is already open", null)
            return
        }
        pending = result
        prefs.edit().putBoolean(KEY_ASKED, true).apply()
        activity.requestPermissions(PERMISSIONS, REQUEST_CODE)
    }

    private fun openSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", activity.packageName, null),
        )
        if (intent.resolveActivity(activity.packageManager) == null) return false
        activity.startActivity(intent)
        return true
    }

    /** The result of [Activity.requestPermissions]; true when it was ours. */
    fun onRequestPermissionsResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        pending?.success(status())
        pending = null
        return true
    }

    /** The activity leaves the engine: an open request ends `unavailable`. */
    fun detach() {
        pending?.success("unavailable")
        pending = null
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/nearby_devices_permission"
        private const val PREFS = "golpo_nearby_devices"
        private const val KEY_ASKED = "asked"
        private const val REQUEST_CODE = 721
        private val PERMISSIONS = arrayOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN,
        )

        fun register(messenger: BinaryMessenger, activity: Activity): NearbyDevicesChannel {
            val channel = NearbyDevicesChannel(activity)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(channel)
            return channel
        }
    }
}
