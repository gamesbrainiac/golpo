package me.nafiulis.golpo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CastSessionControllerTest {
    private class Reply : CastReply {
        val answers = mutableListOf<Any?>()

        override fun success(value: Any?) {
            answers += value ?: "ok"
        }

        override fun failure(why: CastFailure) {
            answers += why
        }
    }

    /** Timers on a clock the test moves. */
    private class Clock : CastTimers {
        private class Entry(val at: Long, val block: () -> Unit)

        private val entries = mutableListOf<Entry>()
        var now = 0L
        val waiting get() = entries.size

        override fun schedule(delayMs: Long, block: () -> Unit): CastTimer {
            val entry = Entry(now + delayMs, block)
            entries += entry
            return CastTimer { entries.remove(entry) }
        }

        fun advance(ms: Long) {
            val end = now + ms
            while (true) {
                val next = entries.filter { it.at <= end }.minByOrNull { it.at } ?: break
                entries.remove(next)
                now = next.at
                next.block()
            }
            now = end
        }
    }

    private class Gateway : CastGateway {
        val calls = mutableListOf<String>()
        val done = mutableListOf<(CastOutcome) -> Unit>()
        var session = false
        var reachable = true
        var throwing = false
        var volume: Double? = 0.5
        var media: CastMedia? = null

        private fun request(name: String, answer: (CastOutcome) -> Unit) {
            calls += name
            check(!throwing) { "http://phone.test/secret" }
            done += answer
        }

        override fun hasSession() = session

        var joins = false
        var probes = 0

        /** What a probe says; null: it never answers. */
        var busy: Boolean? = false

        override fun joinsSavedSession() = joins

        override fun probe(deviceId: String, done: (Boolean) -> Unit) {
            probes++
            check(!throwing)
            busy?.let(done)
        }

        override fun address(deviceId: String): String? = if (deviceId == "kitchen") "192.168.1.7" else null

        override fun select(deviceId: String): Boolean {
            calls += "select:$deviceId"
            session = reachable
            return reachable
        }

        override fun end(stopReceiver: Boolean) {
            calls += "end:$stopReceiver"
        }

        override fun load(url: String, positionMs: Long, contentType: String?, done: (CastOutcome) -> Unit) =
            request("load:$url@$positionMs:$contentType", done)

        override fun play(done: (CastOutcome) -> Unit) = request("play", done)

        override fun pause(done: (CastOutcome) -> Unit) = request("pause", done)

        override fun seek(positionMs: Long, done: (CastOutcome) -> Unit) = request("seek:$positionMs", done)

        override fun setRate(rate: Double, done: (CastOutcome) -> Unit) = request("rate:$rate", done)

        override fun setVolume(volume: Double) {
            calls += "volume:$volume"
            check(!throwing)
        }

        override fun volume() = volume

        override fun requestStatus(done: (CastOutcome) -> Unit) = request("status", done)

        override fun media() = media

        override fun close() {
            calls += "close"
        }
    }

    private class Events : CastEvents {
        val connections = mutableListOf<String>()
        val statuses = mutableListOf<CastStatus>()

        override fun connection(token: Long, state: CastConnection) {
            connections += "$token:${state.wire}"
        }

        override fun status(token: Long, status: CastStatus) {
            statuses += status
        }
    }

    private class Wifi : CastWifi {
        val calls = mutableListOf<String>()
        var throwing = false

        override fun keep() {
            calls += "keep"
            check(!throwing)
        }

        override fun letGo() {
            calls += "letGo"
            check(!throwing)
        }
    }

    private val gateway = Gateway()
    private val clock = Clock()
    private val events = Events()
    private val wifi = Wifi()
    private val cast = CastSessionController(gateway, clock, events, wifi = wifi)
    private val session = Any()

    private fun media(state: CastPlayerState, positionMs: Long = 1_000, rate: Double = 1.0, url: String? = "u") =
        CastMedia(state, positionMs, 60_000, rate, url)

    private fun connected(token: Long = 1, session: Any = this.session): Reply {
        val reply = Reply()
        cast.connect(token, "kitchen", reply)
        cast.onStarting(session)
        cast.onStarted(session)
        assertEquals(listOf<Any?>("ok"), reply.answers)
        gateway.calls.clear()
        return reply
    }

    private fun ended(session: Any = this.session) {
        gateway.session = false
        cast.onEnded(session)
    }

    // Connecting.

    @Test
    fun `connect selects the receiver and answers when the session started`() {
        val reply = Reply()
        cast.connect(7, "kitchen", reply)
        assertEquals(listOf("select:kitchen"), gateway.calls)
        assertTrue(reply.answers.isEmpty())
        cast.onStarting(session)
        cast.onStarted(session)
        cast.onStarted(session)
        assertEquals(listOf<Any?>("ok"), reply.answers)
        assertEquals(listOf("7:connected"), events.connections)
        assertEquals("no timer is left", 0, clock.waiting)
    }

    @Test
    fun `connect fails when the receiver is gone or refuses`() {
        gateway.reachable = false
        val gone = Reply()
        cast.connect(1, "kitchen", gone)
        assertEquals(listOf<Any?>(CastFailure.NOT_FOUND), gone.answers)

        gateway.reachable = true
        val refused = Reply()
        cast.connect(2, "kitchen", refused)
        cast.onStarting(session)
        ended()
        assertEquals(listOf<Any?>(CastFailure.FAILED), refused.answers)
        assertTrue(events.connections.isEmpty())
    }

    @Test
    fun `connect times out once, and the session that starts too late is ended`() {
        val reply = Reply()
        cast.connect(1, "kitchen", reply)
        clock.advance(CastLimits.CONNECT_MS)
        assertEquals(listOf<Any?>(CastFailure.TIMEOUT), reply.answers)
        assertEquals("end:true", gateway.calls.last())
        gateway.calls.clear()
        cast.onStarted(session)
        assertEquals(listOf("end:true"), gateway.calls)
        assertEquals(1, reply.answers.size)
        assertTrue(events.connections.isEmpty())
    }

    @Test
    fun `a newer connect replaces the older, whose late start is not taken for it`() {
        val first = Reply()
        val second = Reply()
        val old = Any()
        cast.connect(1, "kitchen", first)
        cast.onStarting(old)
        gateway.session = false
        cast.connect(2, "bedroom", second)
        assertEquals(listOf<Any?>(CastFailure.SUPERSEDED), first.answers)
        cast.onStarted(old)
        cast.onEnded(old)
        assertTrue(second.answers.isEmpty())
        cast.onStarting(session)
        cast.onStarted(session)
        assertEquals(listOf<Any?>("ok"), second.answers)
        assertEquals(listOf("2:connected"), events.connections)
    }

    @Test
    fun `a session the SDK brought back by itself is left alone and ended before a chosen one starts`() {
        gateway.session = true
        gateway.media = media(CastPlayerState.PLAYING)
        cast.onResumed(session)
        cast.onMediaChanged()
        clock.advance(60_000)
        assertTrue(gateway.calls.isEmpty())
        assertTrue(events.connections.isEmpty())
        assertTrue(events.statuses.isEmpty())
        val play = Reply()
        cast.play(play)
        assertEquals(listOf<Any?>(CastFailure.NOT_CONNECTED), play.answers)

        cast.connect(1, "kitchen", Reply())
        assertEquals(listOf("end:false"), gateway.calls)
        ended()
        clock.advance(0)
        assertEquals(listOf("end:false", "select:kitchen"), gateway.calls)
    }

    @Test
    fun `connect during a disconnect waits for the end of the old session`() {
        connected()
        val leave = Reply()
        cast.disconnect(true, leave)
        val next = Reply()
        cast.connect(2, "bedroom", next)
        assertEquals(listOf("end:true"), gateway.calls)
        ended()
        clock.advance(0)
        assertEquals(listOf<Any?>("ok"), leave.answers)
        assertEquals("select:bedroom", gateway.calls.last())
        val other = Any()
        cast.onStarting(other)
        cast.onStarted(other)
        assertEquals(listOf<Any?>("ok"), next.answers)
        clock.advance(60_000)
        assertEquals("2:connected", events.connections.last())
    }

    // Leaving.

    @Test
    fun `disconnect passes on whether the receiver stops and answers when it ended`() {
        for (stop in listOf(true, false)) {
            val own = Any()
            connected(session = own)
            val reply = Reply()
            cast.disconnect(stop, reply)
            assertEquals(listOf("end:$stop"), gateway.calls)
            assertTrue(reply.answers.isEmpty())
            ended(own)
            assertEquals(listOf<Any?>("ok"), reply.answers)
            assertEquals("1:disconnected", events.connections.last())
        }
    }

    @Test
    fun `disconnect that is never confirmed fails in time and leaves`() {
        connected()
        val reply = Reply()
        cast.disconnect(true, reply)
        clock.advance(CastLimits.COMMAND_MS)
        assertEquals(listOf<Any?>(CastFailure.TIMEOUT), reply.answers)
        assertEquals(listOf("1:connected", "1:disconnected"), events.connections)
        ended()
        assertEquals(1, reply.answers.size)
        assertEquals(2, events.connections.size)
    }

    @Test
    fun `disconnect ends a connect under way and needs no session`() {
        val nothing = Reply()
        cast.disconnect(true, nothing)
        assertEquals(listOf<Any?>("ok"), nothing.answers)
        assertTrue(gateway.calls.isEmpty())

        val connect = Reply()
        val leave = Reply()
        cast.connect(1, "kitchen", connect)
        cast.onStarting(session)
        cast.disconnect(true, leave)
        assertEquals(listOf<Any?>(CastFailure.SUPERSEDED), connect.answers)
        ended()
        assertEquals(listOf<Any?>("ok"), leave.answers)
        cast.onStarted(session)
        assertEquals(1, connect.answers.size)
        assertTrue("1:connected" !in events.connections)
    }

    // Commands.

    @Test
    fun `every command is sent and answers with the result, once`() {
        connected()
        val expected = listOf(
            "load:http://p.test/1@5000:audio/mpeg" to { r: Reply -> cast.load("http://p.test/1", 5_000, "audio/mpeg", r) },
            "play" to { r: Reply -> cast.play(r) },
            "pause" to { r: Reply -> cast.pause(r) },
            "seek:7000" to { r: Reply -> cast.seek(7_000, r) },
            "rate:1.5" to { r: Reply -> cast.setRate(1.5, r) },
        )
        for ((name, call) in expected) {
            for ((outcome, answer) in listOf(
                CastOutcome.DONE to "ok",
                CastOutcome.FAILED to CastFailure.FAILED,
                CastOutcome.REPLACED to CastFailure.SUPERSEDED,
            )) {
                val reply = Reply()
                call(reply)
                assertEquals(name, gateway.calls.last())
                assertTrue(reply.answers.isEmpty())
                gateway.done.last()(outcome)
                gateway.done.last()(CastOutcome.DONE)
                clock.advance(CastLimits.COMMAND_MS)
                assertEquals(name, listOf<Any?>(answer), reply.answers)
            }
        }
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `a command without an answer times out and its late answer is dropped`() {
        connected()
        val reply = Reply()
        cast.seek(1, reply)
        clock.advance(CastLimits.COMMAND_MS - 1)
        assertTrue(reply.answers.isEmpty())
        clock.advance(1)
        gateway.done.last()(CastOutcome.DONE)
        assertEquals(listOf<Any?>(CastFailure.TIMEOUT), reply.answers)
    }

    @Test
    fun `an SDK that throws is a failure and not a crash`() {
        connected()
        gateway.throwing = true
        val calls = listOf<(Reply) -> Unit>(
            { cast.load("u", 0, null, it) },
            { cast.play(it) },
            { cast.setVolume(0.9, it) },
            { cast.requestStatus(it) },
        )
        for (call in calls) {
            val reply = Reply()
            call(reply)
            assertEquals(listOf<Any?>(CastFailure.FAILED), reply.answers)
        }
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `bad arguments and a missing session are refused without a call`() {
        val offline = Reply()
        cast.seek(1, offline)
        cast.setVolume(0.5, offline)
        cast.requestStatus(offline)
        assertEquals(List<Any?>(3) { CastFailure.NOT_CONNECTED }, offline.answers)
        connected()
        val bad = Reply()
        cast.setRate(Double.NaN, bad)
        cast.setRate(0.0, bad)
        cast.setVolume(Double.NaN, bad)
        cast.load("", 0, null, bad)
        assertEquals(List<Any?>(4) { CastFailure.BAD_ARGUMENTS }, bad.answers)
        assertTrue(gateway.calls.isEmpty())
    }

    @Test
    fun `a rate outside the SDK's range asks for the nearest`() {
        connected()
        cast.setRate(3.0, Reply())
        cast.setRate(0.25, Reply())
        assertEquals(listOf("rate:2.0", "rate:0.5"), gateway.calls)
    }

    @Test
    fun `volume answers when the receiver reports it, or after a moment when it never does`() {
        connected()
        val heard = Reply()
        cast.setVolume(0.8, heard)
        gateway.volume = 0.6
        cast.onVolumeChanged()
        assertTrue("another volume is not the answer", heard.answers.isEmpty())
        gateway.volume = 0.79
        cast.onVolumeChanged()
        assertEquals(listOf<Any?>("ok"), heard.answers)

        val fixed = Reply()
        cast.setVolume(5.0, fixed)
        assertEquals("volume:1.0", gateway.calls.last())
        clock.advance(CastLimits.VOLUME_SETTLE_MS)
        cast.onVolumeChanged()
        assertEquals(listOf<Any?>("ok"), fixed.answers)
    }

    // The connection.

    @Test
    fun `a drop ends the calls under way, and the same session comes back`() {
        connected()
        val play = Reply()
        cast.play(play)
        cast.onSuspended(session)
        cast.onSuspended(session)
        assertEquals(listOf<Any?>(CastFailure.NOT_CONNECTED), play.answers)
        val during = Reply()
        cast.pause(during)
        assertEquals(listOf<Any?>(CastFailure.NOT_CONNECTED), during.answers)
        gateway.media = media(CastPlayerState.PLAYING, positionMs = 1)
        cast.onResumed(session)
        assertEquals(listOf("1:connected", "1:reconnecting", "1:connected"), events.connections)
        assertTrue("nothing remembered from before the drop is reported", events.statuses.isEmpty())
        gateway.media = media(CastPlayerState.PLAYING, positionMs = 9_000)
        gateway.done.last()(CastOutcome.DONE)
        assertEquals(listOf(9_000L), events.statuses.map { it.positionMs })
    }

    @Test
    fun `the end of the session ends its calls, also while suspended`() {
        connected()
        val seek = Reply()
        val status = Reply()
        val volume = Reply()
        cast.seek(1, seek)
        cast.requestStatus(status)
        cast.setVolume(0.9, volume)
        cast.onEnded(Any())
        assertTrue("another session's end is not ours", seek.answers.isEmpty())
        ended()
        ended()
        for (reply in listOf(seek, status, volume)) assertEquals(listOf<Any?>(CastFailure.ENDED), reply.answers)
        assertEquals(listOf("1:connected", "1:disconnected"), events.connections)

        val other = Any()
        connected(token = 2, session = other)
        cast.onSuspended(other)
        ended(other)
        assertEquals("2:disconnected", events.connections.last())
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `close answers everything, stops the receiver and is silent afterwards`() {
        connected()
        val play = Reply()
        cast.play(play)
        cast.close()
        cast.close()
        assertEquals(listOf<Any?>(CastFailure.ENDED), play.answers)
        assertEquals(listOf("play", "end:true", "close"), gateway.calls)
        val count = events.connections.size
        ended()
        cast.onMediaChanged()
        assertEquals(count, events.connections.size)
        assertEquals(0, clock.waiting)
        val late = Reply()
        cast.connect(2, "kitchen", late)
        cast.disconnect(true, late)
        assertEquals(listOf<Any?>(CastFailure.ENDED, "ok"), late.answers)
    }

    // Status.

    private fun asked(media: CastMedia?): Any? {
        gateway.media = media
        val reply = Reply()
        cast.requestStatus(reply)
        gateway.done.last()(CastOutcome.DONE)
        return reply.answers.single()
    }

    @Test
    fun `a status answer holds what the contract asks for`() {
        connected()
        assertEquals(
            mapOf(
                "positionMs" to 1_000L, "playing" to true, "rate" to 1.5, "volume" to 0.5,
                "item" to "loaded", "url" to "u", "durationMs" to 60_000L,
            ),
            asked(media(CastPlayerState.PLAYING, rate = 1.5)),
        )
        assertEquals("ok", asked(null).also { assertNull(gateway.media) })
        assertEquals("ok", asked(media(CastPlayerState.NONE)))
    }

    @Test
    fun `buffering counts as playing only for an item that is to play`() {
        connected()
        cast.load("u", 0, null, Reply())
        fun playing() = (asked(media(CastPlayerState.BUFFERING)) as Map<*, *>)["playing"]
        assertEquals(false, playing())
        cast.play(Reply())
        assertEquals(true, playing())
        cast.pause(Reply())
        gateway.done.last()(CastOutcome.FAILED)
        assertEquals("a refused pause changes nothing", true, playing())
        cast.pause(Reply())
        assertEquals(false, playing())
    }

    @Test
    fun `a receiver that forgets a finished item is still told as finished until the next load`() {
        connected()
        gateway.media = media(CastPlayerState.FINISHED)
        cast.onMediaChanged()
        assertEquals("finished", events.statuses.single().item)
        val answer = asked(null) as Map<*, *>
        assertEquals("finished", answer["item"])
        assertEquals(false, answer["playing"])
        cast.load("v", 0, null, Reply())
        assertEquals("ok", asked(null))
    }

    @Test
    fun `a rate of zero while paused is not a rate`() {
        connected()
        asked(media(CastPlayerState.PLAYING, rate = 1.5))
        assertEquals(1.5, (asked(media(CastPlayerState.PAUSED, rate = 0.0)) as Map<*, *>)["rate"])
    }

    @Test
    fun `a replaced status request is answered by the newer one`() {
        connected()
        gateway.media = media(CastPlayerState.PAUSED)
        val first = Reply()
        val second = Reply()
        cast.requestStatus(first)
        cast.requestStatus(second)
        gateway.done[0](CastOutcome.REPLACED)
        assertTrue(first.answers.isEmpty())
        gateway.done[1](CastOutcome.DONE)
        assertEquals(1, first.answers.size)
        assertEquals(first.answers, second.answers)
    }

    @Test
    fun `a playing receiver is asked once a second and only its answers are reported`() {
        connected()
        gateway.media = media(CastPlayerState.PLAYING)
        cast.onMediaChanged()
        assertEquals(1, events.statuses.size)
        clock.advance(3_000)
        assertEquals(3, gateway.calls.count { it == "status" })
        assertEquals("a silent receiver is not reported as alive", 1, events.statuses.size)
        gateway.done.last()(CastOutcome.DONE)
        assertEquals(2, events.statuses.size)
        gateway.media = media(CastPlayerState.PAUSED)
        cast.onMediaChanged()
        gateway.calls.clear()
        clock.advance(10_000)
        assertTrue(gateway.calls.isEmpty())
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `the poll never replaces a request somebody waits for, also after that timed out`() {
        connected()
        gateway.media = media(CastPlayerState.PLAYING)
        cast.onMediaChanged()
        val reply = Reply()
        cast.requestStatus(reply)
        clock.advance(CastLimits.COMMAND_MS - 1)
        assertEquals(1, gateway.calls.count { it == "status" })
        clock.advance(1_001)
        assertEquals(listOf<Any?>(CastFailure.TIMEOUT), reply.answers)
        assertTrue(gateway.calls.count { it == "status" } > 1)
    }

    // A receiver in use (task 7.24).

    @Test
    fun `a receiver that plays for another app is refused as busy and left alone`() {
        gateway.busy = true
        val reply = Reply()
        cast.connect(1, "kitchen", reply)
        assertEquals(listOf<Any?>(CastFailure.BUSY), reply.answers)
        assertEquals("busy", CastFailure.BUSY.code)
        assertTrue("nothing was selected or ended", gateway.calls.isEmpty())
        assertTrue(events.connections.isEmpty())
        assertEquals("no timer is left", 0, clock.waiting)
    }

    @Test
    fun `take over selects the receiver without asking who uses it`() {
        gateway.busy = true
        val reply = Reply()
        cast.connect(1, "kitchen", reply, takeOver = true)
        assertEquals(0, gateway.probes)
        assertEquals(listOf("select:kitchen"), gateway.calls)
        cast.onStarted(session)
        assertEquals(listOf<Any?>("ok"), reply.answers)
    }

    @Test
    fun `a receiver that does not say who uses it is tried`() {
        gateway.busy = null
        cast.connect(1, "kitchen", Reply())
        assertTrue(gateway.calls.isEmpty())
        clock.advance(CastLimits.PROBE_MS)
        assertEquals(listOf("select:kitchen"), gateway.calls)

        gateway.throwing = true
        gateway.session = false
        gateway.calls.clear()
        ended()
        cast.connect(2, "bedroom", Reply())
        assertEquals(listOf("select:bedroom"), gateway.calls)
    }

    @Test
    fun `a disconnect while the receiver is asked selects nothing later`() {
        gateway.busy = null
        val reply = Reply()
        cast.connect(1, "kitchen", reply)
        cast.disconnect(stopReceiver = true, reply = Reply())
        clock.advance(CastLimits.CONNECT_MS)
        assertEquals(1, reply.answers.size)
        assertTrue(gateway.calls.none { it.startsWith("select") })
    }

    @Test
    fun `the address is the receiver's, and none for an unknown one`() {
        assertEquals("192.168.1.7", cast.receiverAddress("kitchen"))
        assertNull(cast.receiverAddress("bedroom"))
        cast.close()
        assertNull(cast.receiverAddress("kitchen"))
    }

    // A session that outlived the app (task 7.24).

    private var stored = 0L

    private fun memory() = StoredCastMemory({ stored }, { stored = it }, { 5_000_000_000 + clock.now })

    private fun restarted(): CastSessionController = CastSessionController(gateway, clock, events, memory())

    /** The app was killed while it cast. */
    private fun killed() {
        val before = restarted()
        before.connect(1, "kitchen", Reply())
        before.onStarted(session)
        gateway.calls.clear()
        gateway.session = false
        gateway.joins = true
    }

    @Test
    fun `without a session of an earlier run nothing is touched`() {
        val reply = Reply()
        restarted().endLeftover(reply)
        assertEquals(listOf<Any?>(LEFTOVER_NONE), reply.answers)
        assertTrue(gateway.calls.isEmpty())
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `the session the app was killed in is joined and stopped, and never reported`() {
        killed()
        val again = restarted()
        val reply = Reply()
        events.connections.clear()
        again.endLeftover(reply)
        assertTrue(reply.answers.isEmpty())
        gateway.session = true
        val joined = Any()
        again.onResumed(joined)
        assertEquals(listOf("end:true"), gateway.calls)
        assertTrue("not before the receiver confirmed", reply.answers.isEmpty())
        gateway.session = false
        again.onEnded(joined)
        assertEquals(listOf<Any?>(LEFTOVER_ENDED), reply.answers)
        assertTrue(events.connections.isEmpty())
        assertEquals("forgotten", 0L, stored)
        assertEquals(0, clock.waiting)
    }

    @Test
    fun `a receiver that cannot be reached is unconfirmed, and still ends when it is joined later`() {
        killed()
        val again = restarted()
        val reply = Reply()
        again.endLeftover(reply)
        clock.advance(CastLimits.LEFTOVER_MS)
        assertEquals(listOf<Any?>(LEFTOVER_UNCONFIRMED), reply.answers)
        again.onResumed(session)
        assertEquals(listOf("end:true"), gateway.calls)
        again.onEnded(session)
        assertEquals(0L, stored)
    }

    @Test
    fun `a failed join tells a receiver that is done from one that is silent`() {
        killed()
        val done = Reply()
        restarted().apply { endLeftover(done) }.onResumeFailed(session, gone = true)
        assertEquals(listOf<Any?>(LEFTOVER_ENDED), done.answers)
        assertEquals(0L, stored)

        killed()
        val silent = Reply()
        restarted().apply { endLeftover(silent) }.onResumeFailed(session, gone = false)
        assertEquals(listOf<Any?>(LEFTOVER_UNCONFIRMED), silent.answers)
        assertTrue("asked again at the next start", stored > 0)
    }

    @Test
    fun `an ended session and an old one leave nothing behind`() {
        val first = restarted()
        first.connect(1, "kitchen", Reply())
        first.onStarted(session)
        assertTrue(stored > 0)
        gateway.session = false
        first.onEnded(session)
        assertEquals(0L, stored)

        killed()
        clock.advance(StoredCastMemory.KEEP_MS + 1)
        val reply = Reply()
        restarted().endLeftover(reply)
        assertEquals(listOf<Any?>(LEFTOVER_NONE), reply.answers)
    }

    @Test
    fun `the mark of a session is written now and then, not with every status`() {
        var writes = 0
        var now = 1_000L
        val memory = StoredCastMemory({ 0 }, { writes++ }, { now })
        repeat(20) {
            memory.touch()
            now += 1_000
        }
        assertEquals(1, writes)
        now += StoredCastMemory.TOUCH_MS
        memory.touch()
        assertEquals(2, writes)
    }

    // Keeping Wi-Fi awake (PLY-727).

    private fun reports(state: CastPlayerState, url: String? = "u") {
        gateway.media = media(state, url = url)
        cast.onMediaChanged()
    }

    /** A session that plays the file at "u", which the phone serves. */
    private fun playing(session: Any = this.session) {
        connected(session = session)
        cast.load("u", 0, null, Reply())
        reports(CastPlayerState.PAUSED)
        assertTrue("connected and loaded is not enough", wifi.calls.isEmpty())
        reports(CastPlayerState.PLAYING)
        assertEquals(listOf("keep"), wifi.calls)
    }

    private val once = listOf("keep", "letGo")

    @Test
    fun `Wi-Fi is taken once while the receiver plays, however long, and let go on pause`() {
        playing()
        repeat(1_800) {
            clock.advance(CastLimits.POLL_MS)
            reports(if (it % 60 == 0) CastPlayerState.BUFFERING else CastPlayerState.PLAYING)
        }
        assertEquals(listOf("keep"), wifi.calls)
        reports(CastPlayerState.PAUSED)
        assertEquals(once, wifi.calls)
        clock.advance(CastLimits.WIFI_MS)
        assertEquals(once, wifi.calls)
        reports(CastPlayerState.PLAYING)
        assertEquals(once + "keep", wifi.calls)
    }

    @Test
    fun `Wi-Fi is let go when the file ends, fails or is gone`() {
        for (state in listOf(CastPlayerState.FINISHED, CastPlayerState.FAILED, CastPlayerState.NONE)) {
            wifi.calls.clear()
            val own = Any()
            playing(own)
            reports(state)
            assertEquals("$state", once, wifi.calls)
            cast.disconnect(true, Reply())
            ended(own)
            assertEquals("$state", once, wifi.calls)
        }
    }

    @Test
    fun `Wi-Fi is let go when the session is left, lost, replaced or its engine is gone`() {
        val ways = listOf<Pair<String, (Any) -> Unit>>(
            "left" to { cast.disconnect(true, Reply()) },
            "lost" to { ended(it) },
            "lost while suspended" to {
                cast.onSuspended(it)
                ended(it)
            },
            "replaced" to { cast.connect(2, "bedroom", Reply()) },
            "closed" to { cast.close() },
        )
        for ((name, end) in ways) {
            wifi.calls.clear()
            val own = Any()
            playing(own)
            end(own)
            assertEquals(name, once, wifi.calls)
            if (name != "closed") {
                cast.disconnect(true, Reply())
                ended(own)
                clock.advance(CastLimits.CONNECT_MS)
            }
            assertEquals(name, once, wifi.calls)
        }
    }

    @Test
    fun `Wi-Fi is kept through a short drop, and not for a receiver that stays silent`() {
        playing()
        cast.onSuspended(session)
        clock.advance(30_000)
        assertEquals("Dart waits this long", listOf("keep"), wifi.calls)
        cast.onResumed(session)
        reports(CastPlayerState.PLAYING)
        clock.advance(CastLimits.WIFI_MS - 1)
        assertEquals(listOf("keep"), wifi.calls)
        clock.advance(1)
        assertEquals(once, wifi.calls)
    }

    @Test
    fun `Wi-Fi is not kept for an item this phone does not serve`() {
        connected()
        reports(CastPlayerState.PLAYING, url = "other")
        assertTrue("nothing was loaded", wifi.calls.isEmpty())
        cast.load("u", 0, null, Reply())
        reports(CastPlayerState.PLAYING, url = "other")
        assertTrue(wifi.calls.isEmpty())
        reports(CastPlayerState.PLAYING)
        reports(CastPlayerState.PLAYING, url = "other")
        assertEquals(once, wifi.calls)
    }

    @Test
    fun `a Wi-Fi lock that Android refuses breaks nothing`() {
        wifi.throwing = true
        playing()
        reports(CastPlayerState.PAUSED)
        assertEquals(once, wifi.calls)
        assertEquals(3, events.statuses.size)
    }
}
