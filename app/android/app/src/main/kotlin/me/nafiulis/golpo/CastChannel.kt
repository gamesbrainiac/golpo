package me.nafiulis.golpo

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.ApplicationMetadata
import com.google.android.gms.cast.Cast
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.CastStatusCodes
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaSeekOptions
import com.google.android.gms.cast.MediaStatus
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionManager
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.GoogleApiClient
import com.google.android.gms.common.api.PendingResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Cast for Golpo: discovery for the "Play on" picker (add-playback task 7.8) and the session with
 * the chosen receiver (task 7.23), through
 * `play-services-cast-framework`. Channel `me.nafiulis.golpo/cast`:
 *
 * - `startDiscovery` (`appId`, the receiver application id from Dart's
 *   `CastReceiverConfig.appId`): starts an active scan for receivers of that
 *   application and answers `scanning`, or `unavailable` when Google Play
 *   services (or the Cast framework) are missing or too old. It never throws.
 *   Receivers are pushed to Dart as the `devices` call, a list of
 *   `{id, name}` maps, now and on every change while scanning.
 * - `stopDiscovery`: stops the scan; answers null.
 * - `endLeftover` (`appId`): stops a receiver that still plays for a run of the app that was killed;
 *   answers `none`, `ended` or `unconfirmed`. It touches the Cast framework only when that run left a
 *   mark ([CastMemory]).
 * - `receiverAddress` (`id`): the receiver's address on the network, or null. It is not logged.
 * - The session calls: `connect` (`session`, a number Dart picks, `id` and `takeOver`?; `busy` when
 *   another app plays there and `takeOver` is not true), `load` (`url`,
 *   `positionMs`, `contentType`?), `play`, `pause`, `seek` (`positionMs`), `setRate` (`rate`),
 *   `setVolume` (`volume`), `requestStatus` (answers a status map or null) and `disconnect`
 *   (`stopReceiver`). [CastSessionController] holds their rules. A failure is an error whose code
 *   is a [CastFailure.code]; it has no message and no details.
 * - Pushed to Dart during a session, each with its `session` number: `connection` (`state`:
 *   `connected`, `reconnecting`, `disconnected`) and `status` (`status`: a status map).
 *
 * It needs no activity (the scan is a MediaRouter callback, the session belongs to the process), so
 * [GolpoApplication] registers it on every engine with the application context; an activity that
 * is recreated changes nothing. [unregister] ends the session of an engine that is gone.
 *
 * **Everything that touches Google Play services is in this file** (this
 * class, [SdkCastGateway] and [CastOptionsProvider]) plus the one Gradle dependency and the
 * manifest meta-data for the options provider, so the open distribution can
 * keep them a deliberate, optional dependency of both flavours
 * (add-open-distribution task 2.11, design: the open APK may carry the library but nothing
 * may need the services). Nothing here runs at app start, unless the app was killed while it cast
 * (`endLeftover`): the manifest meta-data below is only
 * read when [CastContext.getSharedInstance] is called, and that happens after
 * [CastAvailability] said the services are usable, once per process. A device without Play
 * services (or with a too-old or disabled one) gets `unavailable`, with no dialog, no
 * notification and no repeated calls.
 */
class CastChannel private constructor(
    private val context: Context,
    private val channel: MethodChannel,
    private val availability: CastAvailability,
    private val memory: CastMemory,
) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newSingleThreadExecutor { task ->
        Thread(task, "golpo-cast-probe").apply { isDaemon = true }
    }
    private var router: MediaRouter? = null
    private var selector: MediaRouteSelector? = null
    private var callback: MediaRouter.Callback? = null

    /** The session side; null until the Cast framework started. */
    private var sessions: CastSessionController? = null
    private var closed = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startDiscovery" -> startDiscoveryGuarded(call.argument<String>("appId"), result)
            "stopDiscovery" -> {
                stopDiscovery()
                result.success(null)
            }
            "endLeftover" -> endLeftover(call.argument<String>("appId"), result)
            "receiverAddress" -> result.success(call.argument<String>("id")?.let { sessions?.receiverAddress(it) })
            in SESSION_CALLS -> onSessionCall(call, ChannelCastReply(result))
            else -> result.notImplemented()
        }
    }

    private fun onSessionCall(call: MethodCall, reply: CastReply) {
        val cast = sessions
        if (cast == null) {
            // Without the framework there is no session to leave either.
            return if (call.method == "disconnect") reply.success(null) else reply.failure(CastFailure.UNAVAILABLE)
        }
        val bad = { reply.failure(CastFailure.BAD_ARGUMENTS) }
        val position = call.number("positionMs")?.toLong()
        when (call.method) {
            "connect" -> {
                val token = call.number("session")?.toLong()
                val id = call.argument<Any>("id") as? String
                if (token == null || id.isNullOrEmpty()) {
                    bad()
                } else {
                    cast.connect(token, id, reply, takeOver = call.argument<Any>("takeOver") == true)
                }
            }
            "load" -> {
                val url = call.argument<Any>("url") as? String
                val contentType = call.argument<Any>("contentType") as? String
                if (url == null || position == null) bad() else cast.load(url, position, contentType, reply)
            }
            "play" -> cast.play(reply)
            "pause" -> cast.pause(reply)
            "seek" -> if (position == null) bad() else cast.seek(position, reply)
            "setRate" -> call.number("rate")?.let { cast.setRate(it.toDouble(), reply) } ?: bad()
            "setVolume" -> call.number("volume")?.let { cast.setVolume(it.toDouble(), reply) } ?: bad()
            "requestStatus" -> cast.requestStatus(reply)
            "disconnect" -> cast.disconnect(call.argument<Any>("stopReceiver") != false, reply)
        }
    }

    private fun MethodCall.number(name: String): Number? = argument<Any>(name) as? Number

    private fun startSessions(castContext: CastContext) {
        if (sessions != null) return
        val gateway = SdkCastGateway(context, castContext.sessionManager)
        val timers = CastTimers { delayMs, block ->
            val task = Runnable { block() }
            main.postDelayed(task, delayMs)
            CastTimer { main.removeCallbacks(task) }
        }
        val events = object : CastEvents {
            override fun connection(token: Long, state: CastConnection) =
                channel.invokeMethod("connection", mapOf("session" to token, "state" to state.wire))

            override fun status(token: Long, status: CastStatus) =
                channel.invokeMethod("status", mapOf("session" to token, "status" to status.toMap()))
        }
        val controller = CastSessionController(gateway, timers, events, memory, WifiLockHold(context))
        gateway.listen(controller)
        sessions = controller
    }

    /** The engine is gone: the scan and the session end and nothing keeps this object. */
    private fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        stopDiscovery()
        sessions?.close()
        sessions = null
        worker.shutdown()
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

    /**
     * Without a mark of an earlier run the answer is `none` and nothing of Cast is touched. With one,
     * starting the framework makes the SDK join the saved session ([CastOptionsProvider]).
     */
    private fun endLeftover(appId: String?, result: MethodChannel.Result) {
        if (!memory.isRecent()) return result.success(LEFTOVER_NONE)
        worker.execute {
            val available = availability.isAvailable()
            main.post {
                val cast = if (available && !closed) {
                    try {
                        startFramework(appId)
                        sessions
                    } catch (e: Throwable) {
                        null
                    }
                } else {
                    null
                }
                if (cast == null) result.success(LEFTOVER_UNCONFIRMED) else cast.endLeftover(ChannelCastReply(result))
            }
        }
    }

    /** Creates the shared Cast context (reads [CastOptionsProvider]); fails when the framework cannot start. */
    private fun startFramework(appId: String?) {
        receiverAppId = appId?.takeIf { it.isNotEmpty() }
            ?: CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID
        startSessions(CastContext.getSharedInstance(context))
    }

    private fun startDiscovery(appId: String?): String {
        if (callback != null) return "scanning"
        if (closed) return "unavailable"
        return try {
            startFramework(appId)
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
                mapOf("id" to castDeviceId(route), "name" to route.name)
            }
        channel.invokeMethod("devices", devices)
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/cast"
        private val SESSION_CALLS = setOf(
            "connect", "load", "play", "pause", "seek", "setRate", "setVolume", "requestStatus", "disconnect",
        )
        private const val MEMORY = "golpo_cast_session"
        private const val MEMORY_KEY = "open_at"
        private val engines = HashMap<BinaryMessenger, CastChannel>()

        /** The id Dart knows a receiver by. */
        fun castDeviceId(route: MediaRouter.RouteInfo): String =
            CastDevice.getFromBundle(route.extras)?.deviceId ?: route.id

        /** The receiver application id [CastOptionsProvider] hands the framework. */
        @Volatile
        var receiverAppId: String = CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID

        /** Whether the SDK was told to join the saved session and has not said yet how that went. */
        @Volatile
        var joiningSaved = false

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = MethodChannel(messenger, CHANNEL)
            // The one question to Google Play services: a usable version, yes or no. It only
            // reads state; nothing here ever calls the resolution helpers (error dialog,
            // notification, makeGooglePlayServicesAvailable).
            val availability = CastAvailability {
                GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) ==
                    ConnectionResult.SUCCESS
            }
            val cast = CastChannel(context.applicationContext, channel, availability, memoryOf(context))
            channel.setMethodCallHandler(cast)
            synchronized(engines) { engines.put(messenger, cast) }?.close()
        }

        /** The mark of a running session: one time in the app's preferences. */
        fun memoryOf(context: Context): CastMemory {
            val store = context.applicationContext.getSharedPreferences(MEMORY, Context.MODE_PRIVATE)
            return StoredCastMemory(
                load = { store.getLong(MEMORY_KEY, 0) },
                save = { store.edit().putLong(MEMORY_KEY, it).apply() },
                now = System::currentTimeMillis,
            )
        }

        /** The Flutter engine of [messenger] is gone. */
        fun unregister(messenger: BinaryMessenger) {
            synchronized(engines) { engines.remove(messenger) }?.close()
        }
    }
}

/** Passes one answer on; [CastSessionController] sees to it that there is exactly one. */
private class ChannelCastReply(private val result: MethodChannel.Result) : CastReply {
    override fun success(value: Any?) = result.success(value)

    override fun failure(why: CastFailure) = result.error(why.code, null, null)
}

/**
 * [CastGateway] over the Cast SDK, for one [CastSessionController]. It holds the application context
 * only. A session starts by selecting the receiver's route, which the SDK's `SessionManager` follows.
 */
private class SdkCastGateway(
    private val context: Context,
    private val manager: SessionManager,
) : CastGateway {
    /** Held for as long as sessions may run: MediaRouter itself keeps only a weak reference to it. */
    private val router = MediaRouter.getInstance(context)
    private var listener: CastGatewayListener? = null

    private val handler = Handler(Looper.getMainLooper())

    /** The session whose media client and volume are listened to. */
    private var watched: CastSession? = null
    private var client: RemoteMediaClient? = null

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarting(session: CastSession) {
            listener?.onStarting(session)
        }

        override fun onSessionStarted(session: CastSession, sessionId: String) {
            watch(session)
            listener?.onStarted(session)
        }

        override fun onSessionStartFailed(session: CastSession, error: Int) = over(session)

        override fun onSessionEnding(session: CastSession) {}

        override fun onSessionEnded(session: CastSession, error: Int) = over(session)

        override fun onSessionResuming(session: CastSession, sessionId: String) {}

        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) {
            CastChannel.joiningSaved = false
            watch(session)
            listener?.onResumed(session)
        }

        override fun onSessionResumeFailed(session: CastSession, error: Int) {
            CastChannel.joiningSaved = false
            if (watched === session) unwatch()
            listener?.onResumeFailed(session, gone = error == CastStatusCodes.APPLICATION_NOT_RUNNING)
        }

        override fun onSessionSuspended(session: CastSession, reason: Int) {
            listener?.onSuspended(session)
        }
    }

    private val mediaCallback = object : RemoteMediaClient.Callback() {
        override fun onStatusUpdated() {
            listener?.onMediaChanged()
        }
    }

    private val volumeListener = object : Cast.Listener() {
        override fun onVolumeChanged() {
            listener?.onVolumeChanged()
        }
    }

    fun listen(to: CastGatewayListener) {
        listener = to
        manager.addSessionManagerListener(sessionListener, CastSession::class.java)
    }

    override fun close() {
        listener = null
        unwatch()
        manager.removeSessionManagerListener(sessionListener, CastSession::class.java)
    }

    private fun over(session: CastSession) {
        if (watched === session) unwatch()
        listener?.onEnded(session)
    }

    private fun watch(session: CastSession) {
        unwatch()
        watched = session
        session.addCastListener(volumeListener)
        client = session.remoteMediaClient?.also { it.registerCallback(mediaCallback) }
    }

    private fun unwatch() {
        client?.unregisterCallback(mediaCallback)
        client = null
        watched?.removeCastListener(volumeListener)
        watched = null
    }

    override fun hasSession(): Boolean = manager.currentCastSession != null

    override fun joinsSavedSession(): Boolean = CastChannel.joiningSaved

    private fun routeOf(deviceId: String): MediaRouter.RouteInfo? = router.routes.firstOrNull {
        it.isEnabled && !it.isDefaultOrBluetooth && CastChannel.castDeviceId(it) == deviceId
    }

    @Suppress("DEPRECATION")
    override fun address(deviceId: String): String? {
        val device = watched?.castDevice?.takeIf { it.deviceId == deviceId }
            ?: routeOf(deviceId)?.let { CastDevice.getFromBundle(it.extras) }
        // The phone's own address is an IPv4 one, so the receiver comes from its IPv4 address.
        return device?.ipAddress?.hostAddress
    }

    /**
     * Connects to the receiver without launching anything and reads what runs there. The framework has
     * no call for this before a session, so it takes the older client API of the same library, which is
     * marked deprecated. What cannot be read counts as not busy.
     */
    @Suppress("DEPRECATION")
    override fun probe(deviceId: String, done: (Boolean) -> Unit) {
        val device = routeOf(deviceId)?.let { CastDevice.getFromBundle(it.extras) } ?: return done(false)
        var client: GoogleApiClient? = null
        var open = true
        val finish = { busy: Boolean ->
            if (open) {
                open = false
                try {
                    client?.disconnect()
                } catch (e: Exception) {
                    // It was not connected.
                }
                done(busy)
            }
        }
        val options = Cast.CastOptions.Builder(
            device,
            object : Cast.Listener() {
                override fun onApplicationMetadataChanged(metadata: ApplicationMetadata?) {
                    handler.post { finish(isOtherApp(metadata)) }
                }
            },
        ).build()
        val built = GoogleApiClient.Builder(context)
            .addApi(Cast.API, options)
            .addConnectionCallbacks(
                object : GoogleApiClient.ConnectionCallbacks {
                    override fun onConnected(hint: Bundle?) {
                        // The status follows as onApplicationMetadataChanged; an idle receiver may send none.
                        handler.postDelayed({ finish(false) }, STATUS_WAIT_MS)
                    }

                    override fun onConnectionSuspended(cause: Int) = finish(false)
                },
            )
            .addOnConnectionFailedListener { finish(false) }
            .build()
        client = built
        // The caller stops waiting after a while; the connection must not stay.
        handler.postDelayed({ finish(false) }, CastLimits.PROBE_MS)
        built.connect()
    }

    /** The idle screen of a receiver is an application too. */
    private fun isOtherApp(metadata: ApplicationMetadata?): Boolean =
        metadata != null && metadata.applicationId != IDLE_SCREEN_APP_ID

    override fun select(deviceId: String): Boolean {
        val route = routeOf(deviceId) ?: return false
        // Selecting the selected route again would start nothing.
        if (route.isSelected) router.unselect(MediaRouter.UNSELECT_REASON_DISCONNECTED)
        router.selectRoute(route)
        return true
    }

    override fun end(stopReceiver: Boolean) {
        manager.endCurrentSession(stopReceiver)
        // A start that is not a session yet ends with its route.
        val route = router.selectedRoute
        if (!route.isDefaultOrBluetooth && CastDevice.getFromBundle(route.extras) != null) {
            router.unselect(
                if (stopReceiver) MediaRouter.UNSELECT_REASON_STOPPED else MediaRouter.UNSELECT_REASON_DISCONNECTED,
            )
        }
    }

    private fun send(done: (CastOutcome) -> Unit, request: RemoteMediaClient.() -> PendingResult<out RemoteMediaClient.MediaChannelResult>) {
        val media = client ?: return done(CastOutcome.FAILED)
        media.request().setResultCallback { result ->
            done(
                when (result.status.statusCode) {
                    CastStatusCodes.SUCCESS -> CastOutcome.DONE
                    CastStatusCodes.REPLACED -> CastOutcome.REPLACED
                    else -> CastOutcome.FAILED
                },
            )
        }
    }

    override fun load(url: String, positionMs: Long, contentType: String?, done: (CastOutcome) -> Unit) = send(done) {
        val item = MediaInfo.Builder(url).setStreamType(MediaInfo.STREAM_TYPE_BUFFERED)
        if (contentType != null) item.setContentType(contentType)
        load(
            MediaLoadRequestData.Builder()
                .setMediaInfo(item.build())
                .setAutoplay(false)
                .setCurrentTime(positionMs)
                .setPlaybackRate(1.0)
                .build(),
        )
    }

    override fun play(done: (CastOutcome) -> Unit) = send(done) { play() }

    override fun pause(done: (CastOutcome) -> Unit) = send(done) { pause() }

    override fun seek(positionMs: Long, done: (CastOutcome) -> Unit) = send(done) {
        seek(
            MediaSeekOptions.Builder()
                .setPosition(positionMs)
                .setResumeState(MediaSeekOptions.RESUME_STATE_UNCHANGED)
                .build(),
        )
    }

    override fun setRate(rate: Double, done: (CastOutcome) -> Unit) = send(done) { setPlaybackRate(rate) }

    override fun requestStatus(done: (CastOutcome) -> Unit) = send(done) { requestStatus() }

    override fun setVolume(volume: Double) {
        val session = checkNotNull(watched)
        session.volume = volume
        // Turning a muted speaker up is meant to be heard.
        if (volume > 0 && session.isMute) session.isMute = false
    }

    override fun volume(): Double? = watched?.volume

    override fun media(): CastMedia? {
        val media = client ?: return null
        val status = media.mediaStatus ?: return null
        val info = status.mediaInfo
        return CastMedia(
            state = when (status.playerState) {
                MediaStatus.PLAYER_STATE_PLAYING -> CastPlayerState.PLAYING
                MediaStatus.PLAYER_STATE_PAUSED -> CastPlayerState.PAUSED
                MediaStatus.PLAYER_STATE_BUFFERING, MediaStatus.PLAYER_STATE_LOADING -> CastPlayerState.BUFFERING
                MediaStatus.PLAYER_STATE_IDLE -> when (status.idleReason) {
                    MediaStatus.IDLE_REASON_FINISHED -> CastPlayerState.FINISHED
                    // Stopped by somebody else, or not playable: either way the receiver gave it up.
                    MediaStatus.IDLE_REASON_CANCELED, MediaStatus.IDLE_REASON_ERROR -> CastPlayerState.FAILED
                    else -> CastPlayerState.NONE
                }
                else -> CastPlayerState.NONE
            },
            positionMs = media.approximateStreamPosition,
            durationMs = info?.streamDuration,
            rate = status.playbackRate,
            url = info?.contentId,
        )
    }

    private companion object {
        /** The receiver's idle screen ("Backdrop"). */
        const val IDLE_SCREEN_APP_ID = "E8C28D3C"

        /** How long a connected receiver may take to say what runs on it. */
        const val STATUS_WAIT_MS = 1_200L
    }
}

/**
 * The Cast framework's options, named in the manifest: the receiver
 * application is the one Dart sent with `startDiscovery`
 * (the Default Media Receiver unless `CastReceiverConfig.appId` says otherwise).
 *
 * A saved session is not resumed: after a restart the listener chooses the speaker again (spec "No
 * automatic cast"). The one exception is a session the app was killed in ([CastMemory]): the SDK joins
 * it, which is the only way to stop that speaker, and [CastSessionController] ends it at once. The reconnection service stays on (the default), because it brings a running
 * session back after a network drop. Without `CastMediaOptions` the SDK shows no media notification
 * and makes no media session next to Golpo's own.
 */
class CastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions {
        val join = CastChannel.memoryOf(context).isRecent()
        CastChannel.joiningSaved = join
        return CastOptions.Builder()
            .setReceiverApplicationId(CastChannel.receiverAppId)
            .setResumeSavedSession(join)
            .build()
    }

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}
