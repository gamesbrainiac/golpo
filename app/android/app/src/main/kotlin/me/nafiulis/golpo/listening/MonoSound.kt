package me.nafiulis.golpo.listening

import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

/**
 * Collects decoded sound between two times and makes the recogniser's format of it: 16 kHz, one channel,
 * 16 bit, little endian. In memory only.
 */
class MonoSound(private val fromUs: Long, private val toUs: Long) {
    private var rate = 0
    private var samples = FloatArray(0)
    private var count = 0

    val milliseconds: Int get() = if (rate == 0) 0 else (count * 1000L / rate).toInt()

    /**
     * Adds [frames] moments of [channels] values each, from -1 to 1, the first of which sounds at [timeUs].
     * False when the rate has changed, which no audiobook does in the middle.
     */
    fun add(timeUs: Long, rate: Int, channels: Int, frames: Int, value: (Int) -> Float): Boolean {
        if (this.rate == 0) this.rate = rate
        if (this.rate != rate) return false
        val skip = ceil((fromUs - timeUs) * rate / 1e6).toLong().coerceIn(0, frames.toLong()).toInt()
        val end = ceil((toUs - timeUs) * rate / 1e6).toLong().coerceIn(0, frames.toLong()).toInt()
        if (end <= skip) return true
        if (count + end - skip > samples.size) samples = samples.copyOf(maxOf(samples.size * 2, count + end - skip))
        for (i in skip until end) {
            var sum = 0f
            for (c in 0 until channels) sum += value(i * channels + c)
            samples[count++] = sum / channels
        }
        return true
    }

    /** All of it as the recogniser wants it. A plain copy at 16 kHz, else through a short low-pass filter. */
    fun pcm16k(): ByteArray {
        if (rate == 0) return ByteArray(0)
        val step = rate.toDouble() / SoundFeed.RATE
        val length = (count / step).toInt()
        val out = ByteArray(length * 2)
        // Above 8 kHz nothing can be kept; without the filter it would come back as noise.
        val cut = minOf(1.0, 1 / step)
        val reach = SIDE / cut
        for (n in 0 until length) {
            val centre = n * step
            val value = if (rate == SoundFeed.RATE) {
                samples[n].toDouble()
            } else {
                var sum = 0.0
                var weight = 0.0
                for (i in maxOf(0, ceil(centre - reach).toInt())..minOf(count - 1, floor(centre + reach).toInt())) {
                    val x = (i - centre) * cut
                    val w = (if (x == 0.0) 1.0 else sin(PI * x) / (PI * x)) * (0.5 + 0.5 * cos(PI * x / SIDE))
                    sum += samples[i] * w
                    weight += w
                }
                if (weight == 0.0) 0.0 else sum / weight
            }
            val whole = Math.round(value * 32767).coerceIn(-32768, 32767).toInt()
            out[n * 2] = whole.toByte()
            out[n * 2 + 1] = (whole shr 8).toByte()
        }
        return out
    }

    private companion object {
        /** How many waves the filter reaches to each side. */
        const val SIDE = 12
    }
}
