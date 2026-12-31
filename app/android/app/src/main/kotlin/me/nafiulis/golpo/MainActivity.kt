package me.nafiulis.golpo

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import me.nafiulis.golpo.downloads.QueueNotifications
import me.nafiulis.golpo.listening.ListeningChannel
import me.nafiulis.golpo.readaloud.ReadAloudChannel

/**
 * The activity audio_service binds to, plus the one platform call Golpo
 * needs of its own: the Android 13 notification permission (task 2.7).
 * Channel `me.nafiulis.golpo/notification_permission`, methods `status` and
 * `request`, answering `granted`, `denied` or `notRequired` (before API 33).
 * It also answers the Nearby devices permission ([NearbyDevicesChannel]) and
 * the one for the local network ([LocalNetworkPermissionChannel]), and
 * passes the files other apps share or open with Golpo on ([IncomingFilesChannel]).
 * "Find the place by listening" ([ListeningChannel]) is here too: its one
 * permission question needs a window, and it stops when the app is not seen.
 * Reading a summary aloud ([ReadAloudChannel]) stops then as well, and keeps the screen on.
 * They need this activity, so they are registered while it is attached to
 * the engine and handed back to [GolpoApplication]'s `unavailable` answer
 * when it leaves (PLY-606). The channels that need no activity are
 * registered on every engine by [GolpoApplication].
 */
class MainActivity : AudioServiceActivity() {
    private var pending: MethodChannel.Result? = null
    private var nearbyDevices: NearbyDevicesChannel? = null
    private var localNetwork: LocalNetworkPermissionChannel? = null
    private var incomingFiles: IncomingFilesChannel? = null
    private var listening: ListeningChannel? = null
    private var readAloud: ReadAloudChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(::onCall)
        nearbyDevices = NearbyDevicesChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        localNetwork = LocalNetworkPermissionChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        // Files shared or opened with Golpo (task 2.13): the intent this
        // activity was started with, then every later one.
        incomingFiles = IncomingFilesChannel.register(flutterEngine.dartExecutor.binaryMessenger).also {
            it.accept(intent)
        }
        listening = ListeningChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        readAloud = ReadAloudChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)
        // The download notification's Resume and Cancel buttons (SRD-327).
        QueueNotifications.acceptLaunch(this, intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        incomingFiles?.accept(intent)
        QueueNotifications.acceptLaunch(this, intent)
    }

    override fun onStart() {
        super.onStart()
        listening?.onSeen(true)
        readAloud?.onSeen(true)
    }

    override fun onStop() {
        listening?.onSeen(false)
        readAloud?.onSeen(false)
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The engine goes on without this activity (the media service keeps
        // playing): no handler may keep a destroyed activity.
        GolpoApplication.registerActivityChannelsUnavailable(flutterEngine.dartExecutor.binaryMessenger)
        nearbyDevices?.detach()
        nearbyDevices = null
        localNetwork?.detach()
        localNetwork = null
        incomingFiles?.detach()
        incomingFiles = null
        listening?.detach()
        listening = null
        readAloud?.detach()
        readAloud = null
        pending?.success("unavailable")
        pending = null
        super.cleanUpFlutterEngine(flutterEngine)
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
        if (localNetwork?.onRequestPermissionsResult(requestCode) == true) return
        if (listening?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        if (requestCode != REQUEST_CODE) return
        pending?.success(status())
        pending = null
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/notification_permission"
        private const val REQUEST_CODE = 207
    }
}
