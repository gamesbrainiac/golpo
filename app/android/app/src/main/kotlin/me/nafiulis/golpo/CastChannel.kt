package me.nafiulis.golpo

import android.content.Context
import android.os.Handler
import android.os.Looper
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
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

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
 * keep them a deliberate, optional dependency of both flavours
 * (add-open-distribution task 2.11, design: the open APK may carry the library but nothing
 * may need the services). Nothing here runs at app start: the manifest meta-data below is only
 * read when [CastContext.getSharedInstance] is called, and that happens after
 * [CastAvailability] said the services are usable, once per process. A device without Play
 * services (or with a too-old or disabled one) gets `unavailable`, with no dialog, no
 * notification and no repeated calls.
 */
class CastChannel private constructor(
    private val context: Context,
    private val channel: MethodChannel,
    private val availability: CastAvailability,
) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newSingleThreadExecutor { task ->
        Thread(task, "golpo-cast-probe").apply { isDaemon = true }
    }
    private var router: MediaRouter? = null
    private var selector: MediaRouteSelector? = null
    private var callback: MediaRouter.Callback? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startDiscovery" -> startDiscoveryGuarded(call.argument<String>("appId"), result)
            "stopDiscovery" -> {
                stopDiscovery()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * The availability check runs once, on a worker thread (it is a binder call to Play services
     * and may block), and never shows Google's resolution UI: it only reads the state. A known
     * "no" answers at once without touching Play services again. Everything after a "yes"
     * (CastContext, MediaRouter) needs the main thread, where the answer is posted back.
     */
    private fun startDiscoveryGuarded(appId: String?, result: MethodChannel.Result) {
        if (callback != null) return result.success("scanning")
        if (availability.answer == false) return result.success("unavailable")
        worker.execute {
            val available = availability.isAvailable()
            main.post {
                result.success(if (available) startDiscovery(appId) else "unavailable")
            }
        }
    }

    private fun startDiscovery(appId: String?): String {
        if (callback != null) return "scanning"
        return try {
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
            availability.markUnavailable()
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
            // The one question to Google Play services: a usable version, yes or no. It only
            // reads state; nothing here ever calls the resolution helpers (error dialog,
            // notification, makeGooglePlayServicesAvailable).
            val availability = CastAvailability {
                GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) ==
                    ConnectionResult.SUCCESS
            }
            channel.setMethodCallHandler(CastChannel(context, channel, availability))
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
