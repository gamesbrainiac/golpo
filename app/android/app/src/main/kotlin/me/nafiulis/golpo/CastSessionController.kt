package me.nafiulis.golpo

/**
 * The Cast session behind the `RemoteTransport` contract of `golpo_core` (add-playback task 7.23),
 * without a class of the Cast SDK or of Android, so unit tests need no device: the SDK is a
 * [CastGateway], time is a [CastTimers], Dart is a [CastEvents] and one [CastReply] per call.
 *
 * Everything runs on the main thread (the SDK demands it), so nothing here is synchronised.
 *
 * - **Every call answers exactly once**, within its limit in [CastLimits]: with the SDK's result, or
 *   with a [CastFailure] when the time is up, the connection drops, the session ends, a newer call
 *   replaces it or the engine goes away.
 * - **Only [connect] starts a session.** One that the SDK brings along by itself is not reported, gets
 *   no command and is ended when the listener chooses a receiver. One of an earlier run of the app
 *   ([CastMemory]) is ended as soon as the SDK joins it ([endLeftover]).
 * - **A receiver in use is not taken** unless the call says so: [connect] asks what runs there first and
 *   answers [CastFailure.BUSY], with nothing changed on the receiver.
 * - **The phone's Wi-Fi is kept awake ([CastWifi]) only while the receiver plays the file this phone
 *   serves** (task 7.27): from the first report that it plays, until one that it does not (pause, end,
 *   error, another app's item), the end of the session or [close]. Every such report renews it, and
 *   without one it goes after [CastLimits.WIFI_MS]. So it lasts through a short drop of the connection.
 * - A failure is a fixed word. No address, title, device name or SDK message is passed on or logged.
 */
class CastSessionController(
    private val gateway: CastGateway,
    private val timers: CastTimers,
    private val events: CastEvents,
    private val memory: CastMemory = NoCastMemory,
    private val wifi: CastWifi = NoCastWifi,
) : CastGatewayListener {
    private enum class Phase {
        /** No session of ours. */
        IDLE,

        /** A receiver was chosen; an earlier session has to end first. */
        CLEARING,

        /** Asks what runs on the receiver; nothing is selected yet. */
        PROBING,

        /** The receiver was selected and has not accepted yet. */
        CONNECTING,
        CONNECTED,

        /** The session exists, the receiver cannot be reached; the SDK tries by itself. */
        SUSPENDED,

        /** [disconnect] waits for the SDK to confirm. */
        ENDING,
    }

    /** One call under way: answers once, and its timer goes with the answer. */
    private inner class Call(private val reply: CastReply, limitMs: Long, onLimit: (Call) -> Unit) {
        var open = true
            private set
        private val timer = timers.schedule(limitMs) { if (open) onLimit(this) }

        fun succeed(value: Any? = null) = finish { reply.success(value) }

        fun fail(why: CastFailure) = finish { reply.failure(why) }

        private fun finish(answer: () -> Unit) {
            if (!open) return
            open = false
            timer.cancel()
            commands.remove(this)
            answer()
        }
    }

    private var phase = Phase.IDLE
    private var closed = false

    /** Dart's number for the session; every event carries it, so Dart can drop a late one. */
    private var token = 0L
    private var deviceId = ""

    /** The SDK's session object, known once it starts. */
    private var session: Any? = null

    /** The session before this one: late news of it is not about this one. */
    private var previous: Any? = null
    private var connecting: Call? = null
    private val disconnects = mutableListOf<Call>()
    private val commands = mutableSetOf<Call>()

    /** A start was given up before the SDK said how it went: it must not become a session. */
    private var lateStart = false

    /** The listener agreed to take the receiver from another app. */
    private var takeOver = false

    // A session of an earlier run.

    /** The app died while it cast: a session the SDK joins by itself is that one, and it must end. */
    private var leftover = memory.isRecent()
    private var leftoverCall: Call? = null

    /** The SDK joined it and was told to end it. */
    private var leftoverEnding = false

    /**
     * Ends the session of an earlier run, which the SDK joins by its saved id when it starts
     * ([CastGateway.joinsSavedSession]). Answers `none`, `ended` or `unconfirmed` (the receiver was not
     * reached in time; it still ends when it is joined later).
     */
    fun endLeftover(reply: CastReply) {
        if (closed || !leftover) return reply.success(LEFTOVER_NONE)
        leftoverCall?.succeed(LEFTOVER_UNCONFIRMED)
        leftoverCall = Call(reply, CastLimits.LEFTOVER_MS) { it.succeed(LEFTOVER_UNCONFIRMED) }
        if (guarded(false) { gateway.hasSession() }) {
            stopLeftover()
        } else if (!guarded(false) { gateway.joinsSavedSession() }) {
            // The SDK has run in this process all along and has no session: it is over.
            leftoverOver()
        }
    }

    private fun stopLeftover() {
        leftoverEnding = true
        guarded(Unit) { gateway.end(stopReceiver = true) }
    }

    private fun leftoverOver() {
        leftover = false
        leftoverEnding = false
        memory.forget()
        leftoverCall?.succeed(LEFTOVER_ENDED)
        leftoverCall = null
    }

    override fun onResumeFailed(session: Any, gone: Boolean) {
        if (closed) return
        if (leftover && (phase == Phase.IDLE || phase == Phase.PROBING)) {
            leftoverEnding = false
            if (gone) {
                leftoverOver()
            } else {
                leftoverCall?.succeed(LEFTOVER_UNCONFIRMED)
                leftoverCall = null
            }
        }
        onEnded(session)
    }

    // Connecting and leaving.

    fun connect(token: Long, deviceId: String, reply: CastReply, takeOver: Boolean = false) {
        if (closed) return reply.failure(CastFailure.ENDED)
        connecting?.fail(CastFailure.SUPERSEDED)
        val hadSession = phase == Phase.CONNECTED || phase == Phase.SUSPENDED
        dropSession(CastFailure.SUPERSEDED)
        if (hadSession) events.connection(this.token, CastConnection.DISCONNECTED)
        this.token = token
        this.deviceId = deviceId
        this.takeOver = takeOver
        connecting = Call(reply, CastLimits.CONNECT_MS) { giveUpConnecting(CastFailure.TIMEOUT) }
        val alreadyEnding = phase == Phase.ENDING
        if (alreadyEnding || guarded(false) { gateway.hasSession() }) {
            phase = Phase.CLEARING
            if (!alreadyEnding) guarded(Unit) { gateway.end(stopReceiver = hadSession || leftover) }
        } else {
            probe()
        }
    }

    private fun forgetSession() {
        previous = session ?: previous
        session = null
    }

    /** Asks whether another app plays there. No answer in time counts as free: every Cast app does so. */
    private fun probe() {
        if (takeOver) return select()
        phase = Phase.PROBING
        val asker = connecting
        var open = true
        val answer = { busy: Boolean ->
            if (open) {
                open = false
                if (phase == Phase.PROBING && connecting === asker) {
                    if (busy) {
                        phase = Phase.IDLE
                        asker?.fail(CastFailure.BUSY)
                    } else {
                        select()
                    }
                }
            }
        }
        val limit = timers.schedule(CastLimits.PROBE_MS) { answer(false) }
        val asked = guarded(false) {
            gateway.probe(deviceId) { busy ->
                limit.cancel()
                answer(busy)
            }
            true
        }
        if (!asked) {
            limit.cancel()
            answer(false)
        }
    }

    private fun select() {
        phase = Phase.CONNECTING
        forgetSession()
        lateStart = false
        if (!guarded(false) { gateway.select(deviceId) } && phase == Phase.CONNECTING) {
            phase = Phase.IDLE
            connecting?.fail(CastFailure.NOT_FOUND)
        }
    }

    private fun giveUpConnecting(why: CastFailure) {
        phase = Phase.IDLE
        forgetSession()
        lateStart = true
        guarded(Unit) { gateway.end(stopReceiver = true) }
        connecting?.fail(why)
    }

    fun disconnect(stopReceiver: Boolean, reply: CastReply) {
        if (closed || phase == Phase.IDLE) return reply.success(null)
        disconnects += Call(reply, CastLimits.COMMAND_MS) {
            // A connect may have been made since; its session is not the one to leave.
            if (phase == Phase.ENDING) left(CastFailure.TIMEOUT) else it.fail(CastFailure.TIMEOUT)
        }
        if (phase == Phase.ENDING) return
        val starting = connecting?.open == true
        phase = Phase.ENDING
        connecting?.fail(CastFailure.SUPERSEDED)
        dropSession(CastFailure.ENDED)
        lateStart = starting
        val asked = guarded(false) {
            gateway.end(stopReceiver)
            true
        }
        if (phase != Phase.ENDING) return
        if (!asked) {
            left(CastFailure.FAILED)
        } else if (!guarded(false) { gateway.hasSession() }) {
            left(null)
        }
    }

    /** Golpo is out of the session; [why] is null when the SDK confirmed it. */
    private fun left(why: CastFailure?) {
        phase = Phase.IDLE
        forgetSession()
        if (why == null) memory.forget()
        val waiting = disconnects.toList()
        disconnects.clear()
        events.connection(token, CastConnection.DISCONNECTED)
        for (call in waiting) if (why == null) call.succeed() else call.fail(why)
    }

    /** Ends what belongs to a running session: its calls, its polling and what is known of it. */
    private fun dropSession(why: CastFailure) {
        failCommands(why)
        stopPolling()
        letWifiGo()
        served = null
        statusCalls.clear()
        volumeCalls.clear()
        lastEnd = null
        lastRate = 1.0
        wantsPlay = true
        playing = false
    }

    private fun failCommands(why: CastFailure) {
        for (call in commands.toList()) call.fail(why)
    }

    /** The engine is gone: nobody can control the receiver any more, so it stops. */
    fun close() {
        if (closed) return
        closed = true
        connecting?.fail(CastFailure.ENDED)
        leftoverCall?.succeed(LEFTOVER_UNCONFIRMED)
        dropSession(CastFailure.ENDED)
        for (call in disconnects.toList()) call.succeed()
        disconnects.clear()
        if (phase != Phase.IDLE && phase != Phase.ENDING) guarded(Unit) { gateway.end(stopReceiver = true) }
        phase = Phase.IDLE
        guarded(Unit) { gateway.close() }
    }

    // What the SDK says about sessions.

    override fun onStarting(session: Any) {
        if (closed || phase != Phase.CONNECTING || session === previous) return
        if (this.session == null) this.session = session
    }

    override fun onStarted(session: Any) {
        if (closed) return
        if ((phase == Phase.IDLE || phase == Phase.PROBING) && lateStart) {
            // Too late: nobody waits for this session any more.
            lateStart = false
            guarded(Unit) { gateway.end(stopReceiver = true) }
            return
        }
        if (phase != Phase.CONNECTING || session === previous) return
        if (this.session != null && this.session !== session) return
        this.session = session
        phase = Phase.CONNECTED
        leftover = false
        memory.touch()
        events.connection(token, CastConnection.CONNECTED)
        connecting?.succeed()
        connecting = null
    }

    override fun onResumed(session: Any) {
        if (closed) return
        when (phase) {
            // The SDK joined the receiver instead of launching: the listener did choose it.
            Phase.CONNECTING -> onStarted(session)
            Phase.SUSPENDED -> if (this.session === session) {
                phase = Phase.CONNECTED
                events.connection(token, CastConnection.CONNECTED)
                // What the SDK remembers is from before the drop: only a fresh answer is reported.
                ask()
            }
            // A session nobody asked for: the one of an earlier run ends, any other is left alone.
            Phase.IDLE, Phase.PROBING -> if (leftover) stopLeftover()
            else -> Unit
        }
    }

    override fun onSuspended(session: Any) {
        if (closed || phase != Phase.CONNECTED || this.session !== session) return
        phase = Phase.SUSPENDED
        stopPolling()
        failCommands(CastFailure.NOT_CONNECTED)
        events.connection(token, CastConnection.RECONNECTING)
    }

    /** The session ended, or it could not be started or resumed. */
    override fun onEnded(session: Any) {
        if (closed) return
        when (phase) {
            Phase.IDLE, Phase.PROBING -> {
                lateStart = false
                if (leftoverEnding) leftoverOver()
            }
            Phase.CLEARING -> {
                if (leftover) leftoverOver()
                for (call in disconnects.toList()) call.succeed()
                disconnects.clear()
                // Not from inside the SDK's own callback.
                val waiting = connecting
                timers.schedule(0) { if (phase == Phase.CLEARING && connecting === waiting) probe() }
            }
            Phase.CONNECTING -> if (this.session === session) {
                phase = Phase.IDLE
                forgetSession()
                connecting?.fail(CastFailure.FAILED)
            }
            Phase.CONNECTED, Phase.SUSPENDED -> if (this.session === session) {
                dropSession(CastFailure.ENDED)
                left(null)
            }
            Phase.ENDING -> if (this.session == null || this.session === session) {
                lateStart = false
                left(null)
            }
        }
    }

    /** The address the file server may answer; null when it is not known. */
    fun receiverAddress(deviceId: String): String? =
        if (closed) null else guarded(null) { gateway.address(deviceId) }

    // Commands.

    private fun command(
        reply: CastReply,
        limitMs: Long = CastLimits.COMMAND_MS,
        onLimit: (Call) -> Unit = { it.fail(CastFailure.TIMEOUT) },
    ): Call? {
        if (closed || phase != Phase.CONNECTED) {
            reply.failure(CastFailure.NOT_CONNECTED)
            return null
        }
        return Call(reply, limitMs, onLimit).also { commands += it }
    }

    private fun send(reply: CastReply, onFailure: () -> Unit = {}, start: ((CastOutcome) -> Unit) -> Unit) {
        val call = command(reply) ?: return
        val done = { outcome: CastOutcome ->
            if (call.open) {
                if (outcome == CastOutcome.DONE) {
                    call.succeed()
                } else {
                    onFailure()
                    call.fail(if (outcome == CastOutcome.REPLACED) CastFailure.SUPERSEDED else CastFailure.FAILED)
                }
            }
        }
        if (!guarded(false) { start(done); true }) done(CastOutcome.FAILED)
    }

    /** Loads [url] at [positionMs], paused, at rate 1. */
    fun load(url: String, positionMs: Long, contentType: String?, reply: CastReply) {
        if (url.isEmpty()) return reply.failure(CastFailure.BAD_ARGUMENTS)
        if (phase == Phase.CONNECTED) {
            wantsPlay = false
            lastEnd = null
            lastRate = 1.0
            served = url
        }
        send(reply) { gateway.load(url, positionMs.coerceAtLeast(0), contentType, it) }
    }

    fun play(reply: CastReply) = wish(true, reply) { gateway.play(it) }

    fun pause(reply: CastReply) = wish(false, reply) { gateway.pause(it) }

    private fun wish(play: Boolean, reply: CastReply, start: ((CastOutcome) -> Unit) -> Unit) {
        val before = wantsPlay
        if (phase == Phase.CONNECTED) wantsPlay = play
        send(reply, onFailure = { wantsPlay = before }, start = start)
    }

    fun seek(positionMs: Long, reply: CastReply) = send(reply) { gateway.seek(positionMs.coerceAtLeast(0), it) }

    /** The SDK refuses a rate outside its range, so the nearest one is asked for and the status tells. */
    fun setRate(rate: Double, reply: CastReply) {
        if (!rate.isFinite() || rate <= 0) return reply.failure(CastFailure.BAD_ARGUMENTS)
        send(reply) { gateway.setRate(rate.coerceIn(CastLimits.MIN_RATE, CastLimits.MAX_RATE), it) }
    }

    private val volumeCalls = mutableMapOf<Call, Double>()

    /**
     * The SDK gives no result for the device volume, only a later change event. The call waits for
     * the receiver to report about [volume], so a status asked for after it is not the old one. A
     * receiver with a fixed volume, or one that rounds a lot, reports none: the call then succeeds
     * after [CastLimits.VOLUME_SETTLE_MS] and the status says what the volume really is.
     */
    fun setVolume(volume: Double, reply: CastReply) {
        if (!volume.isFinite()) return reply.failure(CastFailure.BAD_ARGUMENTS)
        val target = volume.coerceIn(0.0, 1.0)
        val call = command(reply, CastLimits.VOLUME_SETTLE_MS) {
            volumeCalls.remove(it)
            it.succeed()
        } ?: return
        volumeCalls[call] = target
        val sent = guarded(false) {
            gateway.setVolume(target)
            true
        }
        if (sent) {
            settleVolume()
        } else {
            volumeCalls.remove(call)
            call.fail(CastFailure.FAILED)
        }
    }

    private fun settleVolume() {
        val now = guarded(null) { gateway.volume() } ?: return
        for ((call, target) in volumeCalls.toMap()) {
            if (Math.abs(now - target) > CastLimits.VOLUME_TOLERANCE) continue
            volumeCalls.remove(call)
            call.succeed()
        }
    }

    override fun onVolumeChanged() {
        if (closed || phase != Phase.CONNECTED) return
        settleVolume()
        push()
    }

    // Status.

    /** Whether the item is to play: Cast says BUFFERING also for an item that was loaded paused. */
    private var wantsPlay = true
    private var playing = false
    private var lastRate = 1.0

    /** How the item ended. A receiver may forget it at once, and the contract still tells it. */
    private var lastEnd: CastStatus? = null

    private var asked = 0L
    private val statusCalls = mutableMapOf<Call, Long>()

    /**
     * Asks the receiver and answers what it says (null: nothing is loaded). The SDK follows one
     * status request at a time and reports the older one as replaced; the newer answer then counts
     * for both, because it was asked for later.
     */
    fun requestStatus(reply: CastReply) {
        val call = command(reply, onLimit = {
            statusCalls.remove(it)
            it.fail(CastFailure.TIMEOUT)
        }) ?: return
        val number = ++asked
        statusCalls[call] = number
        val done = { outcome: CastOutcome -> onAnswer(number, outcome) }
        if (!guarded(false) { gateway.requestStatus(done); true }) done(CastOutcome.FAILED)
    }

    private fun onAnswer(number: Long, outcome: CastOutcome) {
        if (outcome == CastOutcome.REPLACED && number < asked) return
        val answered = statusCalls.filterValues { it <= number }.keys
        if (answered.isEmpty()) return
        statusCalls.keys.removeAll(answered)
        val status = if (outcome == CastOutcome.DONE) status() else null
        for (call in answered) {
            if (outcome == CastOutcome.DONE) call.succeed(status?.toMap()) else call.fail(CastFailure.FAILED)
        }
    }

    private fun status(): CastStatus? {
        val media = guarded(null) { gateway.media() } ?: return lastEnd
        if (media.rate.isFinite() && media.rate > 0) lastRate = media.rate
        val item = when (media.state) {
            CastPlayerState.PLAYING -> {
                wantsPlay = true
                "loaded"
            }
            CastPlayerState.PAUSED -> {
                wantsPlay = false
                "loaded"
            }
            CastPlayerState.BUFFERING -> "buffering"
            CastPlayerState.FINISHED -> "finished"
            CastPlayerState.FAILED -> "failed"
            CastPlayerState.NONE -> return lastEnd
        }
        val over = item == "finished" || item == "failed"
        val status = CastStatus(
            positionMs = if (over) 0 else media.positionMs.coerceAtLeast(0),
            playing = !over && wantsPlay,
            rate = lastRate,
            volume = (guarded(null) { gateway.volume() } ?: 1.0).coerceIn(0.0, 1.0),
            item = item,
            url = media.url,
            durationMs = media.durationMs?.takeIf { it > 0 },
        )
        lastEnd = if (over) status else null
        return status
    }

    override fun onMediaChanged() {
        if (!closed && phase == Phase.CONNECTED) push()
    }

    private var pushes = 0L

    private fun push() {
        val status = status()
        playing = status?.playing == true
        if (status != null) {
            pushes++
            memory.touch()
            events.status(token, status)
        }
        if (playing) startPolling() else stopPolling()
        // Without an address the report is about the item loaded last, as in Dart.
        val ours = served != null && (status?.url == null || status.url == served)
        if (playing && ours) keepWifi() else letWifiGo()
    }

    /** The address of the item loaded last. The phone serves every item: Dart loads no other address. */
    private var served: String? = null
    private var wifiKept = false
    private var wifiLimit: CastTimer? = null

    private fun keepWifi() {
        wifiLimit?.cancel()
        wifiLimit = timers.schedule(CastLimits.WIFI_MS) { letWifiGo() }
        if (wifiKept) return
        wifiKept = true
        guarded(Unit) { wifi.keep() }
    }

    private fun letWifiGo() {
        wifiLimit?.cancel()
        wifiLimit = null
        if (!wifiKept) return
        wifiKept = false
        guarded(Unit) { wifi.letGo() }
    }

    private var poll: CastTimer? = null

    /**
     * A receiver reports changes only. While it plays it is asked once a second, so what Dart gets is
     * the receiver's word; the SDK's own progress listener only counts on, also when the receiver is dead.
     */
    private fun startPolling() {
        if (poll != null) return
        poll = timers.schedule(CastLimits.POLL_MS) {
            poll = null
            if (closed || phase != Phase.CONNECTED || !playing) return@schedule
            startPolling()
            // Never replaces a request somebody waits for.
            if (statusCalls.isEmpty()) ask()
        }
    }

    private fun ask() {
        val number = ++asked
        val before = pushes
        val of = token
        guarded(Unit) {
            gateway.requestStatus { outcome ->
                val current = !closed && phase == Phase.CONNECTED && of == token && number == asked
                if (outcome == CastOutcome.DONE && current && pushes == before) push()
            }
        }
    }

    private fun stopPolling() {
        poll?.cancel()
        poll = null
    }

    /** The SDK throws when a session is on its way out or Play services stopped; that is a failure, not a crash. */
    private inline fun <T> guarded(otherwise: T, body: () -> T): T = try {
        body()
    } catch (e: Exception) {
        otherwise
    }
}

/** Limits of the native side. The first two stay just below those of `CastSessionLimits` in Dart, so its answer comes first. */
object CastLimits {
    const val CONNECT_MS = 14_000L
    const val COMMAND_MS = 9_000L
    const val VOLUME_SETTLE_MS = 1_000L

    /** How long [CastSessionController.connect] waits to hear what runs on the receiver. */
    const val PROBE_MS = 3_000L

    /** How long the SDK may take to join and stop the session of an earlier run. */
    const val LEFTOVER_MS = 8_000L
    const val POLL_MS = 1_000L

    /**
     * How long Wi-Fi is kept awake after the last report that the receiver plays. Longer than Dart waits
     * for a dropped session (`CastSessionLimits.reconnectTimeout`, 30 seconds).
     */
    const val WIFI_MS = 120_000L

    /** Below Dart's `CastSessionLimits.volumeTolerance`. */
    const val VOLUME_TOLERANCE = 0.02

    /** `MediaLoadOptions.PLAYBACK_RATE_MIN` and `PLAYBACK_RATE_MAX`. */
    const val MIN_RATE = 0.5
    const val MAX_RATE = 2.0
}

/** Why a call failed; [code] is all that Dart is told. */
enum class CastFailure(val code: String) {
    BAD_ARGUMENTS("badArguments"),

    /** The receiver is not on the network any more. */
    NOT_FOUND("notFound"),
    TIMEOUT("timeout"),

    /** The receiver or the SDK refused. */
    FAILED("failed"),

    /** There is no session, or the receiver cannot be reached now. */
    NOT_CONNECTED("notConnected"),

    /** The session ended before the answer. */
    ENDED("ended"),

    /** A newer call took its place. */
    SUPERSEDED("superseded"),

    /** The receiver plays for another app and the call did not ask to take it. */
    BUSY("busy"),

    /** No Google Play services, or the Cast framework never started. */
    UNAVAILABLE("unavailable"),
}

/** What [CastSessionController.endLeftover] answers (`CastLeftover` in Dart). */
const val LEFTOVER_NONE = "none"
const val LEFTOVER_ENDED = "ended"
const val LEFTOVER_UNCONFIRMED = "unconfirmed"

enum class CastConnection(val wire: String) {
    CONNECTED("connected"),
    RECONNECTING("reconnecting"),
    DISCONNECTED("disconnected"),
}

/** How the SDK answered a request. */
enum class CastOutcome { DONE, REPLACED, FAILED }

/** NONE: nothing is loaded, or another load is taking its place. */
enum class CastPlayerState { NONE, PLAYING, PAUSED, BUFFERING, FINISHED, FAILED }

/** What the SDK knows of the item on the receiver. */
class CastMedia(
    val state: CastPlayerState,
    val positionMs: Long,
    val durationMs: Long?,
    val rate: Double,
    val url: String?,
)

/** One status for Dart (`RemoteStatus`). No `toString`: it holds an address. */
class CastStatus(
    val positionMs: Long,
    val playing: Boolean,
    val rate: Double,
    val volume: Double,
    val item: String,
    val url: String?,
    val durationMs: Long?,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "positionMs" to positionMs,
        "playing" to playing,
        "rate" to rate,
        "volume" to volume,
        "item" to item,
        "url" to url,
        "durationMs" to durationMs,
    )
}

/** Answers one channel call. */
interface CastReply {
    fun success(value: Any?)

    fun failure(why: CastFailure)
}

/** What Dart is told without asking. The token is the number Dart gave the session. */
interface CastEvents {
    fun connection(token: Long, state: CastConnection)

    fun status(token: Long, status: CastStatus)
}

fun interface CastTimer {
    fun cancel()
}

/**
 * Remembers across runs of the app that a session is open, so the next run can stop a speaker that
 * still plays. It keeps a time and nothing else: no address, no name, no title.
 */
interface CastMemory {
    /** Whether an earlier run left a session open, recently enough that the speaker may still sound. */
    fun isRecent(): Boolean

    /** A session is open now. Cheap: it may be called once a second. */
    fun touch()

    /** The session ended. */
    fun forget()
}

private object NoCastMemory : CastMemory {
    override fun isRecent() = false

    override fun touch() {}

    override fun forget() {}
}

/** Keeps the phone's Wi-Fi out of power saving. Both calls may be made twice, and may throw. */
interface CastWifi {
    fun keep()

    fun letGo()
}

private object NoCastWifi : CastWifi {
    override fun keep() {}

    override fun letGo() {}
}

/** [CastMemory] over one stored number ([load] and [save], 0 for none) and the wall clock. */
class StoredCastMemory(
    private val load: () -> Long,
    private val save: (Long) -> Unit,
    private val now: () -> Long,
) : CastMemory {
    private var written = 0L

    override fun isRecent(): Boolean {
        val at = load()
        return at > 0 && now() - at in -KEEP_MS..KEEP_MS
    }

    override fun touch() {
        val at = now()
        if (written > 0 && at - written in 0 until TOUCH_MS) return
        written = at
        save(at)
    }

    override fun forget() {
        written = 0
        save(0)
    }

    companion object {
        /** A speaker whose file server is gone plays only what it had buffered. */
        const val KEEP_MS = 60 * 60 * 1000L

        /** How often [touch] writes. */
        const val TOUCH_MS = 30_000L
    }
}

/** Runs a block later on the main thread. */
fun interface CastTimers {
    fun schedule(delayMs: Long, block: () -> Unit): CastTimer
}

/**
 * The Cast SDK as the controller needs it, on the main thread. Any call may throw. A `done` may come
 * late, twice or never.
 */
interface CastGateway {
    /** Whether the SDK has a session now, of whatever origin and in whatever state. */
    fun hasSession(): Boolean

    /** Whether the SDK was started to join the session it saved in an earlier run. */
    fun joinsSavedSession(): Boolean

    /** Tells whether another app runs on the receiver, without changing anything there. */
    fun probe(deviceId: String, done: (Boolean) -> Unit)

    /** The receiver's address on the network, or null when it is not known. */
    fun address(deviceId: String): String?

    /** Selects the receiver, which makes the SDK start a session; false when it is not there. */
    fun select(deviceId: String): Boolean

    /** Ends the session or the start under way. */
    fun end(stopReceiver: Boolean)

    fun load(url: String, positionMs: Long, contentType: String?, done: (CastOutcome) -> Unit)

    fun play(done: (CastOutcome) -> Unit)

    fun pause(done: (CastOutcome) -> Unit)

    fun seek(positionMs: Long, done: (CastOutcome) -> Unit)

    fun setRate(rate: Double, done: (CastOutcome) -> Unit)

    fun setVolume(volume: Double)

    /** The device volume, or null without a session. */
    fun volume(): Double?

    fun requestStatus(done: (CastOutcome) -> Unit)

    /** What the last report said, with the position run on since; null when nothing is loaded. */
    fun media(): CastMedia?

    /** Removes every listener. */
    fun close()
}

/** What the SDK reports. `session` is its session object, only ever compared. */
interface CastGatewayListener {
    fun onStarting(session: Any)

    fun onStarted(session: Any)

    /** Back after a suspension, or brought back by the SDK itself. */
    fun onResumed(session: Any)

    fun onSuspended(session: Any)

    /** The SDK could not join a session again; [gone] when the receiver says that it is over. */
    fun onResumeFailed(session: Any, gone: Boolean)

    /** Ended, or failed to start. */
    fun onEnded(session: Any)

    fun onMediaChanged()

    fun onVolumeChanged()
}
