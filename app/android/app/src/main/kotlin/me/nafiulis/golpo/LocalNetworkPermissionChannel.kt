package me.nafiulis.golpo

import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The Android 17 permission to reach the user's own AI server in the home network
 * (add-book-summaries task 2.3). Channel `me.nafiulis.golpo/local_network_permission`:
 *
 * - `status`: `granted`, `denied`, `notRequired` or `unknown`; see [localNetworkStatus]. It never prompts.
 * - `request`: shows the system's question when the status is `denied`, and answers with the status
 *   after it. After a refusal for good Android shows nothing and answers at once.
 *
 * It never runs without a call from Dart, which explains it first: nothing asks at launch. The manifest
 * declares the permission only in a build that targets API 37 or later (`build.gradle.kts`), as Android
 * wants it. MainActivity forwards [onRequestPermissionsResult] here and registers this handler while it
 * is attached to the engine; otherwise the engine answers `unavailable` ([GolpoApplication]).
 */
class LocalNetworkPermissionChannel private constructor(private val activity: Activity) :
    MethodChannel.MethodCallHandler {
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "request" -> request(result)
            else -> result.notImplemented()
        }
    }

    private fun status() = localNetworkStatus(
        device = Build.VERSION.SDK_INT,
        target = activity.applicationInfo.targetSdkVersion,
        granted = activity.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED,
    )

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
        activity.requestPermissions(arrayOf(PERMISSION), REQUEST_CODE)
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
        const val CHANNEL = "me.nafiulis.golpo/local_network_permission"

        /** `Manifest.permission.ACCESS_LOCAL_NETWORK`, which the SDK 36 we compile against does not name. */
        private const val PERMISSION = "android.permission.ACCESS_LOCAL_NETWORK"
        private const val REQUEST_CODE = 203

        fun register(messenger: BinaryMessenger, activity: Activity): LocalNetworkPermissionChannel {
            val channel = LocalNetworkPermissionChannel(activity)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(channel)
            return channel
        }
    }
}

/** The first API level that keeps apps from the local network. */
private const val ENFORCED_FROM = 37

/**
 * Whether an app that targets [target] may reach the local network of a [device] (its API level).
 *
 * Below API 37 there is no such permission. From there on an app with a lower target has it by itself
 * and must not ask; if Android says that it is not [granted] all the same, nobody can say whether the
 * network is open: `unknown`.
 */
internal fun localNetworkStatus(device: Int, target: Int, granted: Boolean): String = when {
    device < ENFORCED_FROM -> "notRequired"
    granted -> "granted"
    target < ENFORCED_FROM -> "unknown"
    else -> "denied"
}
