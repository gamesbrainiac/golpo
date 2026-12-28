package me.nafiulis.golpo.listening

/**
 * One recognition of one window, with the two safeguards against the microphone (locate-by-listening
 * design D6). Android says that a recogniser that does not know `EXTRA_AUDIO_SOURCE` "will open the mic",
 * and there is no way to ask beforehand.
 *
 * 1. **The pipe.** If nobody has read from it [READ_LIMIT_MS] after the start, the recognition is stopped. That
 *    can be a slow start (the recogniser loads its model), so one such miss marks nothing; [MISSES] in a row
 *    mark the device: it does not listen again. An answer without words that came although nobody had read is
 *    a miss too. Only a recognition in which the pipe was read ends the count; a cancel or an error before
 *    that changes nothing. Words that nobody can have read mark the device at once.
 * 2. **The recordings.** Android tells every app when a recording starts or ends, but not whose it is. Any
 *    recording that was not there before the start stops the recognition at once. Then the rule for whose it was:
 *    - It ends within [JUDGE_MS] of our stop: it was the recogniser's. The device is marked.
 *    - It goes on: another app records, for example a dictation keyboard. The device is NOT marked; the
 *      listener is told, and may try again.
 *    - That a second time in a row, with no undisturbed recognition between: the device is marked after all,
 *      because a recogniser may be slow to let go of the microphone. A recording that merely goes on does not
 *      count twice: it is there before the next start.
 *
 * An empty answer is tried once more at normal speed.
 */
class WindowRun(
    private val language: String,
    private val sound: ByteArray,
    private val engines: () -> SpeechEngine,
    private val pipes: () -> SoundPipe,
    private val recordings: Recordings,
    private val marks: DeviceMarks,
    private val later: Later,
    private val spawn: (Runnable) -> Unit,
    /** How long the recogniser took to read, for the facts of a test. */
    private val onRead: (Long) -> Unit = {},
    private val done: (WindowOutcome) -> Unit,
) {
    private enum class Phase { PREPARING, LISTENING, JUDGING, OVER }

    private var phase = Phase.PREPARING
    private var cancelled = false
    private var engine: SpeechEngine? = null
    private var pipe: SoundPipe? = null
    private var feed: SoundFeed? = null
    private var before: Set<Int>? = null
    private var suspects = emptySet<Int>()
    private val words = ArrayList<String>()
    private val timers = ArrayList<() -> Unit>()

    fun begin() {
        // The question also starts the recogniser's process, so that the limit for reading is not spent on that.
        val asked = engines().also { engine = it }
        val answered = answered@{ answer: SpeechLanguages ->
            if (phase != Phase.PREPARING) return@answered
            val choice = chooseLanguage(language, answer)
            if (choice.support == SpeechSupport.READY) {
                listen(choice.tag, asked, SoundFeed.FAST_WAIT_MS)
            } else {
                finish(WindowOutcome.Failure(WindowFailure.NOT_READY, "language-${choice.support.wire}"))
            }
        }
        timers += later.after(LANGUAGES_LIMIT_MS) { answered(SpeechLanguages(error = 0)) }
        asked.languages(language, answered)
    }

    /** Stops at once. [done] still comes, later only while it is being judged who recorded. */
    fun cancel() {
        cancelled = true
        if (phase == Phase.PREPARING || phase == Phase.LISTENING) finish(WindowOutcome.Cancelled)
    }

    private fun listen(tag: String, by: SpeechEngine, waitMs: Long) {
        phase = Phase.LISTENING
        engine = by
        words.clear()
        val sink = try {
            pipes()
        } catch (e: Exception) {
            return finish(WindowOutcome.Failure(WindowFailure.FAILED, "pipe.${e.javaClass.simpleName}"))
        }
        pipe = sink
        val feeding = SoundFeed(sink, sound, waitMs)
        feed = feeding
        if (before == null) {
            before = recordings.active()
            recordings.watch { look(it) }
        }
        val startedAt = later.nowMs
        try {
            by.start(
                tag,
                sink,
                object : SpeechListener {
                    private val mine get() = phase == Phase.LISTENING && engine === by

                    override fun heard(text: String) {
                        if (!mine) return
                        if (!feeding.isRead) return mark("words-without-reading")
                        words += text.split(SPACES).filter { it.isNotEmpty() }
                    }

                    override fun ended() {
                        if (mine) answered(tag, waitMs)
                    }

                    override fun failed(error: Int) {
                        if (!mine) return
                        when {
                            error in NOTHING_HEARD -> answered(tag, waitMs)
                            error in NOT_READY -> finish(failure(WindowFailure.NOT_READY, error))
                            else -> finish(failure(WindowFailure.FAILED, error))
                        }
                    }
                },
            )
        } catch (e: RuntimeException) {
            // The service refused at once. The class alone.
            return finish(WindowOutcome.Failure(WindowFailure.FAILED, "start.${e.javaClass.simpleName}"))
        }
        if (phase != Phase.LISTENING) return
        spawn(feeding)
        timers += later.after(READ_LIMIT_MS) {
            if (phase != Phase.LISTENING || feed !== feeding) return@after
            // Android's message about a recording may still be on its way.
            look(recordings.active())
            if (phase == Phase.LISTENING && !feeding.isRead) missed()
        }
        watchReading(feeding, startedAt)
    }

    /** Notes when the reading began; it decides nothing. */
    private fun watchReading(feeding: SoundFeed, startedAt: Long) {
        timers += later.after(READ_LOOK_MS) {
            if (phase != Phase.LISTENING || feed !== feeding) return@after
            if (feeding.isRead) onRead(later.nowMs - startedAt) else watchReading(feeding, startedAt)
        }
    }

    private fun answered(tag: String, waitMs: Long) {
        look(recordings.active())
        if (phase != Phase.LISTENING) return
        if (feed?.isRead != true) return missed()
        if (words.isNotEmpty() || waitMs == SoundFeed.SLOW_WAIT_MS) {
            finish(WindowOutcome.Words(words.toList()))
        } else {
            // The next one is a recogniser of its own; this one is ended first.
            stopSound()
            listen(tag, engines(), SoundFeed.SLOW_WAIT_MS)
        }
    }

    /** Compares the recordings of all apps with those from before the start. */
    private fun look(now: Set<Int>) {
        when (phase) {
            Phase.LISTENING -> {
                suspects = now - before.orEmpty()
                if (suspects.isEmpty()) return
                stopSound()
                phase = Phase.JUDGING
                timers += later.after(JUDGE_MS) {
                    look(recordings.active())
                    if (phase == Phase.JUDGING) otherApp()
                }
            }
            Phase.JUDGING -> if (now.none { it in suspects }) mark("microphone-opened")
            Phase.PREPARING, Phase.OVER -> Unit
        }
    }

    private fun otherApp() {
        if (marks.disturbed > 0) return mark("microphone-opened-twice")
        marks.disturbed = 1
        finish(WindowOutcome.Failure(WindowFailure.OTHER_RECORDING, "recording-of-another-app"))
    }

    /** Nobody has read the pipe: a slow start, or a recogniser that listens to something else. */
    private fun missed() {
        val misses = marks.unread + 1
        marks.unread = misses
        if (misses >= MISSES) return mark(NOT_READ)
        finish(WindowOutcome.Failure(WindowFailure.NOT_STARTED, NOT_READ))
    }

    /** Switches listening off on this device. */
    private fun mark(cause: String) {
        marks.risk = cause
        finish(WindowOutcome.Failure(WindowFailure.NOT_READY, cause))
    }

    private fun failure(reason: WindowFailure, error: Int) = WindowOutcome.Failure(reason, "$SYSTEM_NAME $error")

    /** The recogniser first: it is what could use the microphone. */
    private fun stopSound() {
        engine?.end()
        if (feed?.isRead == true && marks.unread != 0) marks.unread = 0
        feed?.stop()
        pipe?.close()
        engine = null
        feed = null
        pipe = null
        timers.forEach { it() }
        timers.clear()
        words.clear()
    }

    private fun finish(outcome: WindowOutcome) {
        if (phase == Phase.OVER) return
        if (outcome is WindowOutcome.Words && marks.disturbed != 0) marks.disturbed = 0
        stopSound()
        phase = Phase.OVER
        recordings.unwatch()
        done(if (cancelled) WindowOutcome.Cancelled else outcome)
    }

    companion object {
        /**
         * How long the recogniser may take to begin to read (the owner's choice of 2026-12-28; loading the model
         * took 0.50 s on the owner's tablet). A microphone that Android does not report can be open this long.
         */
        const val READ_LIMIT_MS = 3_000L

        /** So many recognitions in a row without reading mark the device. */
        const val MISSES = 3
        private const val NOT_READ = "pipe-not-read"

        /** How long a recording may outlive our stop and still count as the recogniser's. */
        const val JUDGE_MS = 1_000L
        private const val LANGUAGES_LIMIT_MS = 2_000L
        private const val READ_LOOK_MS = 20L
        private val SPACES = Regex("\\s+")

        // SpeechRecognizer's numbers: ERROR_SPEECH_TIMEOUT and ERROR_NO_MATCH.
        private val NOTHING_HEARD = setOf(6, 7)

        // ERROR_INSUFFICIENT_PERMISSIONS, ERROR_LANGUAGE_NOT_SUPPORTED and ERROR_LANGUAGE_UNAVAILABLE.
        private val NOT_READY = setOf(9, 12, 13)
    }
}
