package me.nafiulis.golpo.listening

import java.io.IOException

/**
 * Gives [sound] (16 kHz, one channel, 16 bit) to the recogniser at a steady pace, and finds out whether
 * anybody reads it (locate-by-listening design D6).
 *
 * **Proof of reading.** A pipe takes [SoundPipe.capacity] bytes before anybody reads, so a write that
 * succeeds proves nothing. First silence is written: one step more than the pipe can hold. Only when all of
 * it is gone from here has somebody read ([isRead]). The first sound of the book comes after that.
 *
 * **Pace.** One step is 100 ms of sound, then [waitMs]. Without the wait the recogniser loses most words.
 */
class SoundFeed(
    private val pipe: SoundPipe,
    private val sound: ByteArray,
    private val waitMs: Long,
    private val sleep: (Long) -> Unit = Thread::sleep,
) : Runnable {
    /** The recogniser has read from the pipe. */
    @Volatile
    var isRead = false
        private set

    @Volatile
    private var stopped = false

    fun stop() {
        stopped = true
    }

    override fun run() {
        try {
            if (!write(ByteArray(pipe.capacity + STEP))) return
            isRead = true
            pipe.handedOver()
            var at = 0
            while (at < sound.size) {
                val end = minOf(at + STEP, sound.size)
                if (!write(sound.copyOfRange(at, end))) return
                at = end
                sleep(waitMs)
            }
            if (!stopped) pipe.closeWriting()
        } catch (_: IOException) {
            // The recogniser closed its end, or the run was cancelled: whoever runs it hears of it there.
        } catch (_: InterruptedException) {
            // As above.
        }
    }

    /** False when it was stopped first. */
    private fun write(bytes: ByteArray): Boolean {
        var at = 0
        while (!stopped) {
            at += pipe.write(bytes, at, bytes.size - at)
            if (at == bytes.size) return true
            sleep(FULL_MS)
        }
        return false
    }

    companion object {
        const val RATE = 16_000

        /** Bytes in 100 ms. */
        const val STEP = RATE / 10 * 2

        /** THE pace: three times normal speed. Measured on the owner's tablet on 2026-12-28: the same words as at normal speed. */
        const val SPEED = 3

        const val FAST_WAIT_MS = 100L / SPEED

        /** Normal speed, for the second try after an empty answer. */
        const val SLOW_WAIT_MS = 100L

        /** How long a full pipe is left alone. */
        private const val FULL_MS = 5L
    }
}
