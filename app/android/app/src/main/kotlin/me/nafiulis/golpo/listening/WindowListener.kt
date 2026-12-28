package me.nafiulis.golpo.listening

/** Which seconds of which file, as Dart asks. [location] is a path or a `content:` address: never log it. */
class SpeechWindow(val id: Int, val location: String, val startMs: Long, val endMs: Long, val language: String) {
    companion object {
        fun of(arguments: Map<*, *>): SpeechWindow? {
            val start = (arguments["startMs"] as? Number)?.toLong() ?: return null
            val end = (arguments["endMs"] as? Number)?.toLong() ?: return null
            if (start < 0 || end <= start || end - start > LONGEST_MS) return null
            return SpeechWindow(
                (arguments["id"] as? Number)?.toInt() ?: return null,
                arguments["location"] as? String ?: return null,
                start,
                end,
                arguments["language"] as? String ?: return null,
            )
        }

        /** No request of Golpo's is longer than 15 seconds. */
        private const val LONGEST_MS = 60_000L
    }
}

/** The sound of a window, or why there is none. */
class CutSound(val sound: ByteArray?, val failure: WindowOutcome.Failure?, val facts: AudioFacts?)

/** Cuts [SpeechWindow]s on a thread of its own; answers on the main thread, always. */
fun interface WindowCutter {
    fun cut(window: SpeechWindow, isCancelled: () -> Boolean, done: (CutSound) -> Unit)
}

/** What a request answers. */
class WindowAnswer(val outcome: WindowOutcome, val audio: AudioFacts?, val times: StepTimes)

/**
 * One request at a time (design D6): a new one cancels the one that runs and waits until that has really ended,
 * so two recognisers never run together. Each request is answered exactly once.
 */
class WindowListener(
    private val desk: ListeningDesk,
    private val cutter: WindowCutter,
    private val later: Later,
    private val run: (language: String, sound: ByteArray, done: (WindowOutcome) -> Unit) -> WindowRun,
) {
    private class Request(val window: SpeechWindow, val askedAt: Long, val answer: (WindowAnswer) -> Unit) {
        var isCancelled = false
        var recognition: WindowRun? = null
    }

    private var running: Request? = null
    private var waiting: Request? = null

    fun recognise(window: SpeechWindow, answer: (WindowAnswer) -> Unit) {
        val request = Request(window, later.nowMs, answer)
        dropWaiting()
        if (running == null) return start(request, waited = null)
        stop(running)
        // Ending can be immediate, and then nothing runs any more.
        if (running == null) start(request, waited = null) else waiting = request
    }

    fun cancel(id: Int) {
        if (waiting?.window?.id == id) dropWaiting()
        if (running?.window?.id == id) stop(running)
    }

    /** The app is no longer seen, or its window goes. */
    fun cancelAll() {
        dropWaiting()
        stop(running)
    }

    private fun dropWaiting() {
        val dropped = waiting ?: return
        waiting = null
        dropped.answer(WindowAnswer(WindowOutcome.Cancelled, null, StepTimes()))
    }

    private fun stop(request: Request?) {
        if (request == null || request.isCancelled) return
        request.isCancelled = true
        request.recognition?.cancel()
    }

    private fun start(request: Request, waited: Int?) {
        running = request
        desk.block()?.let {
            return end(request, WindowOutcome.Failure(WindowFailure.NOT_READY, "support-${it.wire}"), null, StepTimes(waited))
        }
        val cutFrom = later.nowMs
        cutter.cut(request.window, { request.isCancelled }) { cut ->
            val cutMs = (later.nowMs - cutFrom).toInt()
            val sound = cut.sound
            when {
                request.isCancelled -> end(request, WindowOutcome.Cancelled, cut.facts, StepTimes(waited, cutMs))
                sound == null -> end(
                    request,
                    cut.failure ?: WindowOutcome.Failure(WindowFailure.AUDIO_UNREADABLE, "no-sound"),
                    cut.facts,
                    StepTimes(waited, cutMs),
                )
                else -> {
                    val from = later.nowMs
                    val recognition = run(request.window.language, sound) { outcome ->
                        end(request, outcome, cut.facts, StepTimes(waited, cutMs, (later.nowMs - from).toInt()))
                    }
                    request.recognition = recognition
                    recognition.begin()
                }
            }
        }
    }

    private fun end(request: Request, outcome: WindowOutcome, audio: AudioFacts?, times: StepTimes) {
        if (running !== request) return
        running = null
        request.recognition = null
        request.answer(WindowAnswer(if (request.isCancelled) WindowOutcome.Cancelled else outcome, audio, times))
        val next = waiting ?: return
        if (running != null) return
        waiting = null
        start(next, (later.nowMs - next.askedAt).toInt())
    }
}
