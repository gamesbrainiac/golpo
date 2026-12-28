package me.nafiulis.golpo.listening

import java.io.IOException

class FakeFacts(override var sdk: Int = 36, var recogniser: Boolean = true, var allowed: Boolean = true) : DeviceFacts {
    override fun hasOnDeviceRecogniser() = recogniser
    override fun mayRecord() = allowed
}

class FakeMarks : DeviceMarks {
    override var risk: String? = null
    override var refused = false
    override var disturbed = 0
    override var unread = 0
}

/** Time that passes only when a test says so. */
class FakeLater : Later {
    private class Call(val at: Long, val run: () -> Unit)

    private val calls = ArrayList<Call>()
    override var nowMs = 0L
        private set

    override fun after(ms: Long, run: () -> Unit): () -> Unit {
        val call = Call(nowMs + ms, run).also(calls::add)
        return { calls.remove(call) }
    }

    fun pass(ms: Long) {
        val until = nowMs + ms
        while (true) {
            val next = calls.filter { it.at <= until }.minByOrNull { it.at } ?: break
            calls.remove(next)
            nowMs = maxOf(nowMs, next.at)
            next.run()
        }
        nowMs = until
    }

    val isIdle get() = calls.isEmpty()
}

/** A pipe that holds [capacity] bytes, and more only while [isRead]. */
class FakePipe(override val capacity: Int = 16 * 1024, var isRead: Boolean = false) : SoundPipe {
    val written = java.io.ByteArrayOutputStream()
    var handedOver = false
    var writingClosed = false
    var closed = false

    override fun write(bytes: ByteArray, offset: Int, length: Int): Int {
        if (closed || writingClosed) throw IOException("closed")
        val fits = if (isRead) length else minOf(length, capacity - written.size())
        written.write(bytes, offset, fits)
        return fits
    }

    override fun handedOver() {
        handedOver = true
    }

    override fun closeWriting() {
        writingClosed = true
    }

    override fun close() {
        closed = true
    }
}

class FakeEngine(var answer: SpeechLanguages? = SpeechLanguages(installed = listOf("en-US"))) : SpeechEngine {
    var started: String? = null
    var listener: SpeechListener? = null
    var loaded: String? = null
    var loadAnswer: ((String?) -> Unit)? = null
    var ended = 0

    override fun languages(language: String, done: (SpeechLanguages) -> Unit) {
        answer?.let(done)
    }

    override fun load(language: String, done: (String?) -> Unit) {
        loaded = language
        loadAnswer = done
    }

    override fun start(language: String, pipe: SoundPipe, listener: SpeechListener) {
        started = language
        this.listener = listener
    }

    override fun end() {
        ended++
    }
}

class FakeRecordings(var now: Set<Int> = emptySet()) : Recordings {
    private var changed: ((Set<Int>) -> Unit)? = null
    val isWatched get() = changed != null

    override fun active() = now
    override fun watch(changed: (Set<Int>) -> Unit) {
        this.changed = changed
    }

    override fun unwatch() {
        changed = null
    }

    fun become(vararg sessions: Int) {
        now = sessions.toSet()
        changed?.invoke(now)
    }
}
