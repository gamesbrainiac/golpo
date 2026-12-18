package me.nafiulis.golpo

import android.content.Context
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Cast discovery for the "Play on" picker (add-playback task 7.8), through
 * `play-services-cast-framework`. Channel `me.nafiulis.golpo/cast`:
 *
 * - `startDiscovery` (`appId`, the receiver application id from Dart's
 *   `CastReceiverConfig.appId`): starts an active scan for receivers of that
 *   application and answers `scanning`, or `unavailable` when Google Play
 *   services (or the Cast framework) are missing or too old. It never throws.
 *   Receivers are pushed to Dart as the `devices` call, a list of
 *   `{id, name}` maps, now and on every change while scanning.
 * - `stopDiscovery`: stops the scan; answers null.
 * - The session calls (`connect`, `load`, `play`, `pause`, `seek`,
 *   `setRate`, `setVolume`, `disconnect`) are answered `notImplemented`
 *   until the Cast session task (PLY-709).
 *
 * It needs no activity (the scan is a MediaRouter callback), so
 * [GolpoApplication] registers it on every engine.
 *
 * **Everything that touches Google Play services is in this file** (this
 * class and [CastOptionsProvider]) plus the one Gradle dependency and the
 * manifest meta-data for the options provider, so the open distribution can
 * scope them to the store flavour and ship a stub of the same name that
 * always answers `unavailable` (add-open-distribution task 2.11). A device
 * without Play services also gets `unavailable`: every call below is guarded
 * and a missing class counts as unavailable.
 */
class CastChannel private constructor(
    private val context: Context,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {
    private var router: MediaRouter? = null
    private var selector: MediaRouteSelector? = null
    private var callback: MediaRouter.Callback? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startDiscovery" -> result.success(startDiscovery(call.argument<String>("appId")))
            "stopDiscovery" -> {
                stopDiscovery()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startDiscovery(appId: String?): String {
        if (callback != null) return "scanning"
        return try {
            val availability =
                GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context)
            if (availability != ConnectionResult.SUCCESS) return "unavailable"
            receiverAppId = appId?.takeIf { it.isNotEmpty() }
                ?: CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID
            // Creates the shared Cast context (reads CastOptionsProvider) and
            // fails when the framework cannot start.
            CastContext.getSharedInstance(context)
            val mediaRouter = MediaRouter.getInstance(context)
            val routeSelector = MediaRouteSelector.Builder()
                .addControlCategory(CastMediaControlIntent.categoryForCast(receiverAppId))
                .build()
            val routeCallback = object : MediaRouter.Callback() {
                override fun onRouteAdded(r: MediaRouter, route: MediaRouter.RouteInfo) = push()
                override fun onRouteRemoved(r: MediaRouter, route: MediaRouter.RouteInfo) = push()
                override fun onRouteChanged(r: MediaRouter, route: MediaRouter.RouteInfo) = push()
            }
            mediaRouter.addCallback(
                routeSelector,
                routeCallback,
                MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY or
                    MediaRouter.CALLBACK_FLAG_PERFORM_ACTIVE_SCAN,
            )
            router = mediaRouter
            selector = routeSelector
            callback = routeCallback
            push()
            "scanning"
        } catch (e: Throwable) {
            // No Play services class, a framework failure, a MediaRouter
            // failure: Cast is not offered, nothing crashes.
            stopDiscovery()
            "unavailable"
        }
    }

    private fun stopDiscovery() {
        val current = callback
        callback = null
        if (current != null) {
            try {
                router?.removeCallback(current)
            } catch (e: Throwable) {
                // The router is gone with the process state; nothing to undo.
            }
        }
        router = null
        selector = null
    }

    private fun push() {
        val mediaRouter = router ?: return
        val routeSelector = selector ?: return
        val devices = mediaRouter.routes
            .filter { !it.isDefaultOrBluetooth && it.matchesSelector(routeSelector) }
            .map { route ->
                val id = CastDevice.getFromBundle(route.extras)?.deviceId ?: route.id
                mapOf("id" to id, "name" to route.name)
            }
        channel.invokeMethod("devices", devices)
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/cast"

        /** The receiver application id [CastOptionsProvider] hands the framework. */
        @Volatile
        var receiverAppId: String = CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = MethodChannel(messenger, CHANNEL)
            channel.setMethodCallHandler(CastChannel(context, channel))
        }
    }
}

/**
 * The Cast framework's options, named in the manifest: the receiver
 * application is the one Dart sent with `startDiscovery`
 * (the Default Media Receiver unless `CastReceiverConfig.appId` says otherwise).
 */
class CastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions =
        CastOptions.Builder().setReceiverApplicationId(CastChannel.receiverAppId).build()

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}
