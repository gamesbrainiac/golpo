package me.nafiulis.golpo

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRoute2Info
import android.media.MediaRouter
import android.media.MediaRouter2
import android.media.RouteDiscoveryPreference
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/**
 * The Android system output switcher for the "Play on" picker (task 7.18).
 * Channel `me.nafiulis.golpo/output_switcher`:
 *
 * - `sdkInt`: the running API level (Dart picks the strategy from it).
 * - `switchTo` (`id`: the AudioDeviceInfo id as a string, `strategy`:
 *   `mediaRouter2` | `mediaOutputPanel` | `legacyRouter`): answers
 *   `{outcome: moved | systemSwitcherOpened | failed, via: String, reason: String?}`.
 *
 * Strategies, each ending in the next resort when it cannot finish:
 *
 * - `mediaRouter2` (API 34+): a local [MediaRouter2] discovers the system
 *   routes and `transferTo` moves audio to the route matching the device
 *   (the built-in speaker route included). `moved` only when the transfer
 *   callback fires or the system controller's selected route becomes the
 *   target. The built-in and Bluetooth routes are visible to an app only when
 *   it holds BLUETOOTH_CONNECT and BLUETOOTH_SCAN (or MODIFY_AUDIO_ROUTING,
 *   which no app gets): without them no route matches, and an unconfirmed
 *   transfer times out, so the path ends in
 *   [MediaRouter2.showSystemOutputSwitcher] (public since API 34; it returns
 *   false when the app is not in the foreground, which is `failed`). This
 *   channel never requests a permission: the "Play on" picker asks for
 *   Nearby devices through [NearbyDevicesChannel] (task 7.21), and every
 *   call here looks the routes up afresh, so a grant counts at once.
 * - `mediaOutputPanel` (API 33): the legacy MediaRouter attempt below first,
 *   then the Settings media output panel. Its action
 *   (`com.android.settings.panel.action.MEDIA_OUTPUT`, with the package name
 *   extra) is not an SDK constant (Settings.Panel has only volume, Wi-Fi, NFC
 *   and internet), so it is used by literal string and only when an activity
 *   resolves it.
 * - `legacyRouter` (API 26 to 32): [MediaRouter] selects the default (phone)
 *   route or the Bluetooth route for live audio (the framework then turns
 *   A2DP off or on while audio plays); `moved` only when playback is active
 *   and the selected route is the target. Otherwise the Bluetooth settings
 *   screen opens (`systemSwitcherOpened`), because the listener has to
 *   disconnect or pick the device there.
 *
 * It needs no activity (the application context; settings screens start as
 * a new task): [GolpoApplication] registers it on every engine (PLY-606).
 */
class OutputSwitcherChannel private constructor(private val context: Context) :
    MethodChannel.MethodCallHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { main.post(it) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "sdkInt" -> result.success(Build.VERSION.SDK_INT)
            "switchTo" -> switchTo(call, result)
            else -> result.notImplemented()
        }
    }

    private fun switchTo(call: MethodCall, result: MethodChannel.Result) {
        val reply = Reply(result)
        val id = call.argument<String>("id")
        val strategy = call.argument<String>("strategy")
        val device = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .firstOrNull { it.id.toString() == id }
        if (device == null) {
            reply.failed("device_gone", "none")
            return
        }
        try {
            when {
                strategy == "mediaRouter2" && Build.VERSION.SDK_INT >= 34 ->
                    viaMediaRouter2(device, reply)
                strategy == "mediaOutputPanel" && Build.VERSION.SDK_INT >= 33 ->
                    if (!viaLegacyRouter(device, reply)) openMediaOutputPanel(reply)
                else -> if (!viaLegacyRouter(device, reply)) openBluetoothSettings(reply)
            }
        } catch (e: RuntimeException) {
            reply.failed("platform_error: ${e.javaClass.simpleName}", strategy ?: "none")
        }
    }

    // ---- API 34+: MediaRouter2 -------------------------------------------

    @RequiresApi(34)
    private fun viaMediaRouter2(device: AudioDeviceInfo, reply: Reply) {
        val router = MediaRouter2.getInstance(context)
        var finished = false
        var requested = false
        lateinit var routeCallback: MediaRouter2.RouteCallback
        lateinit var transferCallback: MediaRouter2.TransferCallback

        fun target(): MediaRoute2Info? = matchingRoute(router.routes, device)
        fun targetSelected(): Boolean {
            val t = target() ?: return false
            return router.systemController.selectedRoutes.any { it.id == t.id }
        }
        fun finish(action: () -> Unit) {
            if (finished) return
            finished = true
            router.unregisterRouteCallback(routeCallback)
            router.unregisterTransferCallback(transferCallback)
            action()
        }
        fun openSwitcher(why: String) = finish {
            if (router.showSystemOutputSwitcher()) {
                reply.opened("mediaRouter2.showSystemOutputSwitcher: $why")
            } else {
                reply.failed("app_not_in_foreground", "mediaRouter2.showSystemOutputSwitcher")
            }
        }
        fun attempt(last: Boolean) {
            if (finished || requested) return
            val t = target()
            if (t == null) {
                if (last) openSwitcher("no_matching_route")
                return
            }
            if (targetSelected()) {
                finish { reply.moved("mediaRouter2.selected") }
                return
            }
            requested = true
            router.transferTo(t)
            main.postDelayed({
                if (finished) return@postDelayed
                if (targetSelected()) {
                    finish { reply.moved("mediaRouter2.selected") }
                } else {
                    openSwitcher("transfer_unconfirmed")
                }
            }, TRANSFER_TIMEOUT_MS)
        }

        routeCallback = object : MediaRouter2.RouteCallback() {
            // A selected-route change arrives as a route update.
            override fun onRoutesUpdated(routes: MutableList<MediaRoute2Info>) {
                if (finished) return
                if (requested && targetSelected()) {
                    finish { reply.moved("mediaRouter2.selected") }
                } else {
                    attempt(false)
                }
            }
        }
        transferCallback = object : MediaRouter2.TransferCallback() {
            override fun onTransfer(
                oldController: MediaRouter2.RoutingController,
                newController: MediaRouter2.RoutingController,
            ) {
                val t = target()
                if (requested && t != null && newController.selectedRoutes.any { it.id == t.id }) {
                    finish { reply.moved("mediaRouter2.transferTo") }
                }
            }

            override fun onTransferFailure(requestedRoute: MediaRoute2Info) {
                openSwitcher("transfer_failed")
            }
        }
        val preference = RouteDiscoveryPreference.Builder(
            listOf(MediaRoute2Info.FEATURE_LIVE_AUDIO),
            false,
        ).build()
        router.registerRouteCallback(mainExecutor, routeCallback, preference)
        router.registerTransferCallback(mainExecutor, transferCallback)
        main.post { attempt(false) }
        // Routes may arrive after registration; without a match by then the
        // system switcher is the answer.
        main.postDelayed({ attempt(true) }, DISCOVERY_WAIT_MS)
    }

    @RequiresApi(30)
    private fun matchingRoute(routes: List<MediaRoute2Info>, device: AudioDeviceInfo): MediaRoute2Info? {
        if (isPhoneOutput(device)) {
            return routes.firstOrNull { it.type == MediaRoute2Info.TYPE_BUILTIN_SPEAKER }
        }
        val sameKind = routes.filter { sameKind(it.type, device.type) }
        val name = device.productName?.toString()?.trim().orEmpty()
        return sameKind.firstOrNull { name.isNotEmpty() && it.name.toString().trim() == name }
            // A withheld Bluetooth name leaves a generic one: a single
            // candidate of the kind is still unambiguous.
            ?: sameKind.singleOrNull()
    }

    private fun isPhoneOutput(device: AudioDeviceInfo) =
        device.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER ||
            device.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE

    private fun isBluetooth(type: Int) = type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
        type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
        type == AudioDeviceInfo.TYPE_HEARING_AID ||
        (Build.VERSION.SDK_INT >= 31 && (type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
            type == AudioDeviceInfo.TYPE_BLE_SPEAKER))

    private fun sameKind(routeType: Int, deviceType: Int) =
        routeType == deviceType || (isBluetooth(routeType) && isBluetooth(deviceType))

    // ---- API 26 to 33: legacy MediaRouter ---------------------------------

    /** True when the legacy router moved audio and the reply was sent. */
    private fun viaLegacyRouter(device: AudioDeviceInfo, reply: Reply): Boolean {
        if (!audio.isMusicActive) return false
        val router = context.getSystemService(Context.MEDIA_ROUTER_SERVICE) as MediaRouter
        val target: MediaRouter.RouteInfo? = if (isPhoneOutput(device)) {
            router.defaultRoute
        } else if (isBluetooth(device.type)) {
            val name = device.productName?.toString()?.trim().orEmpty()
            val others = (0 until router.routeCount).map { router.getRouteAt(it) }
                .filter {
                    it != router.defaultRoute &&
                        (it.supportedTypes and MediaRouter.ROUTE_TYPE_LIVE_AUDIO) != 0 &&
                        it.deviceType == MediaRouter.RouteInfo.DEVICE_TYPE_BLUETOOTH
                }
            others.firstOrNull { name.isNotEmpty() && it.getName(context).toString() == name }
                ?: others.singleOrNull()
        } else {
            null
        }
        if (target == null) return false
        router.selectRoute(MediaRouter.ROUTE_TYPE_LIVE_AUDIO, target)
        if (router.getSelectedRoute(MediaRouter.ROUTE_TYPE_LIVE_AUDIO) != target) return false
        reply.moved("legacyRouter.selectRoute")
        return true
    }

    // ---- Settings screens --------------------------------------------------

    @RequiresApi(33)
    private fun openMediaOutputPanel(reply: Reply) {
        val intent = Intent(MEDIA_OUTPUT_ACTION)
            .putExtra(MEDIA_OUTPUT_PACKAGE_EXTRA, context.packageName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (intent.resolveActivity(context.packageManager) != null) {
            context.startActivity(intent)
            reply.opened("mediaOutputPanel")
        } else {
            openBluetoothSettings(reply)
        }
    }

    private fun openBluetoothSettings(reply: Reply) {
        val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (intent.resolveActivity(context.packageManager) != null) {
            context.startActivity(intent)
            reply.opened("bluetoothSettings")
        } else {
            reply.failed("no_settings_screen", "bluetoothSettings")
        }
    }

    /** Answers once, however many paths try. */
    private class Reply(private val result: MethodChannel.Result) {
        private var sent = false

        private fun send(outcome: String, via: String, reason: String?) {
            if (sent) return
            sent = true
            result.success(mapOf("outcome" to outcome, "via" to via, "reason" to reason))
        }

        fun moved(via: String) = send("moved", via, null)
        fun opened(via: String) = send("systemSwitcherOpened", via, null)
        fun failed(reason: String, via: String) = send("failed", via, reason)
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/output_switcher"
        private const val MEDIA_OUTPUT_ACTION = "com.android.settings.panel.action.MEDIA_OUTPUT"
        private const val MEDIA_OUTPUT_PACKAGE_EXTRA = "com.android.settings.panel.extra.PACKAGE_NAME"
        private const val DISCOVERY_WAIT_MS = 1500L
        private const val TRANSFER_TIMEOUT_MS = 3000L

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(OutputSwitcherChannel(context))
        }
    }
}
