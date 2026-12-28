package me.nafiulis.golpo.listening

import java.io.ByteArrayOutputStream
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WindowSoundTest {
    private class Bytes(private val all: ByteArray) : FileBytes {
        override val size get() = all.size.toLong()
        override fun read(at: Long, count: Int): ByteArray =
            if (at >= size) ByteArray(0) else all.copyOfRange(at.toInt(), minOf(size, at + count).toInt())
    }

    private val rates = intArrayOf(32, 40, 48, 56, 64, 80, 96, 112, 128)

    /**
     * MPEG-1 Layer III, 44.1 kHz, one channel; the number of the frame stands inside. Like an encoder it makes some
     * frames a byte longer, so that the rate is exact in the long run.
     */
    private fun frame(kbit: Int, number: Int): ByteArray {
        val length = 144 * kbit * 1000L
        val padding = ((number + 1) * length / 44100 - number * length / 44100 - length / 44100).toInt()
        val bytes = ByteArray((length / 44100).toInt() + padding)
        val third = ((rates.indexOf(kbit) + 1) shl 4) or (padding shl 1)
        byteArrayOf(0xFF.toByte(), 0xFB.toByte(), third.toByte(), 0xC0.toByte()).copyInto(bytes)
        // Seven bits in each byte, or it could look like a header.
        for (i in 0..2) bytes[40 + i] = (number shr (14 - 7 * i) and 0x7F).toByte()
        return bytes
    }

    private fun numberIn(piece: CodedPiece) = (40..42).fold(0) { sum, i -> (sum shl 7) or piece.bytes[i].toInt() }

    private fun info(name: String, frames: Int): ByteArray = frame(64, 0).also {
        name.toByteArray().copyInto(it, 21)
        it[28] = 5
        for (i in 0..3) it[29 + i] = (frames shr (24 - 8 * i)).toByte()
    }

    private fun file(frames: Int, rate: (Int) -> Int, head: ByteArray = ByteArray(0)): Bytes {
        val out = ByteArrayOutputStream()
        out.write(head)
        for (i in 0 until frames) out.write(frame(rate(i), i))
        return Bytes(out.toByteArray())
    }

    private val frameUs = 1152 * 1_000_000.0 / 44100

    private fun id3(size: Int) = "ID3".toByteArray() + byteArrayOf(3, 0, 0, 0, 0, (size shr 7).toByte(), (size and 0x7F).toByte()) + ByteArray(size)

    @Test
    fun `a constant rate is found at the player's time, behind a tag and an Info frame`() {
        for (head in listOf(ByteArray(0), id3(3000), id3(3000) + info("Info", 20_000))) {
            val file = file(20_000, { 64 }, head)
            val (kind, start) = kindOf(file)
            assertEquals(AudioKind.MP3, kind)
            val mp3 = Mp3Sound.of(file, start)!!
            assertTrue(mp3.isClockTrusted)
            assertEquals(522.0, mp3.seconds!!, 1.0)
            val pieces = mp3.pieces(300_000_000, 315_000_000).toList()
            assertTrue(pieces.first().timeUs in 299_600_000..300_000_000)
            assertTrue(pieces.last().timeUs in 314_950_000..315_000_000)
            for (piece in pieces) assertEquals(piece.timeUs / frameUs, numberIn(piece).toDouble(), 1.5)
        }
    }

    @Test
    fun `the first seconds begin with the first frame`() {
        val mp3 = Mp3Sound.of(file(2_000, { 64 }), 0)!!
        assertEquals(0L, mp3.pieces(0, 3_000_000).first().timeUs)
    }

    @Test
    fun `a variable rate is counted, and trusted only when it is short and has a table`() {
        val vary = { i: Int -> if (i % 3 == 0) 128 else 48 }
        val short = Mp3Sound.of(file(4_000, vary, info("Xing", 4_000)), 0)!!
        assertTrue(short.isClockTrusted)
        val pieces = short.pieces(60_000_000, 75_000_000).toList()
        val first = Math.round(pieces.first().timeUs / frameUs).toInt()
        assertTrue(pieces.first().bytes.contentEquals(frame(vary(first), first)))
        assertTrue(pieces.last().timeUs in 74_950_000..75_000_000)
        assertFalse(Mp3Sound.of(file(4_000, vary, info("Xing", 40_000)), 0)!!.isClockTrusted)
        assertFalse(Mp3Sound.of(file(4_000, vary), 0)!!.isClockTrusted)
    }

    @Test
    fun `kinds by their first bytes`() {
        fun kind(text: String) = kindOf(Bytes(text.toByteArray(Charsets.ISO_8859_1) + ByteArray(20))).first
        assertEquals(AudioKind.MP4, kind("\u0000\u0000\u0000 ftypM4B "))
        assertEquals(AudioKind.WAV, kind("RIFF1234WAVE"))
        assertEquals(AudioKind.OGG, kind("OggS"))
        assertEquals(AudioKind.FLAC, kind("fLaC"))
        assertEquals(AudioKind.UNKNOWN, kind("what is this"))
        assertEquals(AudioKind.UNKNOWN, kindOf(Bytes(ByteArray(0))).first)
        assertNull(Mp3Sound.of(Bytes(ByteArray(100)), 0))
    }

    @Test
    fun `the window is cut to the sample and mixed to one channel`() {
        val sound = MonoSound(1_000_000, 2_000_000)
        // Two channels at 16 kHz, half a second at a time; the left one is silent.
        for (part in 0 until 6) assertTrue(sound.add(part * 500_000L, 16_000, 2, 8_000) { if (it % 2 == 0) 0f else part / 10f })
        assertEquals(1_000, sound.milliseconds)
        val pcm = sound.pcm16k()
        assertEquals(32_000, pcm.size)
        fun value(i: Int) = ((pcm[i * 2 + 1].toInt() shl 8) or (pcm[i * 2].toInt() and 0xFF)) / 32767.0
        assertEquals(0.10, value(0), 0.001)
        assertEquals(0.15, value(15_999), 0.001)
        assertFalse(sound.add(3_000_000, 44_100, 1, 10) { 0f })
    }

    @Test
    fun `a tone keeps its pitch at 16 kHz, and what cannot be kept is gone`() {
        fun loudest(hertz: Int): Pair<Double, Int> {
            val sound = MonoSound(0, 1_000_000)
            sound.add(0, 44_100, 1, 44_100) { sin(2 * PI * hertz * it / 44_100).toFloat() }
            val pcm = sound.pcm16k()
            val values = (0 until pcm.size / 2).map { ((pcm[it * 2 + 1].toInt() shl 8) or (pcm[it * 2].toInt() and 0xFF)) / 32767.0 }
            val middle = values.subList(1_000, 15_000)
            return middle.maxOf { abs(it) } to middle.zipWithNext().count { (a, b) -> a < 0 && b >= 0 }
        }
        val (loud, waves) = loudest(440)
        assertEquals(1.0, loud, 0.02)
        assertEquals(385.0, waves.toDouble(), 1.0)
        assertTrue(loudest(12_000).first < 0.02)
    }
}
