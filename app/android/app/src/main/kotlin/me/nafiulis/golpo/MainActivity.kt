package me.nafiulis.golpo

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The activity audio_service binds to, plus the one platform call Golpo
 * needs of its own: the Android 13 notification permission (task 2.7).
 * Channel `me.nafiulis.golpo/notification_permission`, methods `status` and
 * `request`, answering `granted`, `denied` or `notRequired` (before API 33).
 */
class MainActivity : AudioServiceActivity() {
    private var pending: MethodChannel.Result? = null
    private var nearbyDevices: NearbyDevicesChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(::onCall)
        SignInStore.register(flutterEngine.dartExecutor.binaryMessenger, this)
        DocumentsChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        SystemVolumeChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        OutputSwitcherChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        nearbyDevices = NearbyDevicesChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "request" -> request(result)
            else -> result.notImplemented()
        }
    }

    private fun status(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return "notRequired"
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        return if (granted) "granted" else "denied"
    }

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
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (nearbyDevices?.onRequestPermissionsResult(requestCode) == true) return
        if (requestCode != REQUEST_CODE) return
        pending?.success(status())
        pending = null
    }

    private companion object {
        const val CHANNEL = "me.nafiulis.golpo/notification_permission"
        const val REQUEST_CODE = 207
    }
}
