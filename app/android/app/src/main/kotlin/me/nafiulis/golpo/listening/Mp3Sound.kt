package me.nafiulis.golpo.listening

/** Bytes of a file at any place. [read] answers fewer at the end. */
interface FileBytes {
    val size: Long
    fun read(at: Long, count: Int): ByteArray
}

/** What a file is, by its first bytes. Its name can be wrong. */
enum class AudioKind(val wire: String) {
    MP4("mp4"),
    WAV("wav"),
    FLAC("flac"),
    OGG("ogg"),
    MP3("mp3"),
    UNKNOWN("unknown"),
}

/** The kind of [file], and where its audio begins (behind ID3 tags, which can hold a cover of megabytes). */
fun kindOf(file: FileBytes): Pair<AudioKind, Long> {
    fun name(bytes: ByteArray, at: Int) = String(bytes, minOf(at, bytes.size), minOf(4, maxOf(0, bytes.size - at)), Charsets.ISO_8859_1)
    val head = file.read(0, 12)
    if (name(head, 4) == "ftyp") return AudioKind.MP4 to 0
    if (name(head, 0) == "RIFF") return AudioKind.WAV to 0
    if (name(head, 0) == "OggS") return AudioKind.OGG to 0
    var start = 0L
    while (true) start += id3Size(file.read(start, 10)) ?: break
    if (name(file.read(start, 4), 0) == "fLaC") return AudioKind.FLAC to start
    return (if (Mp3Sound.firstFrame(file, start) != null) AudioKind.MP3 else AudioKind.UNKNOWN) to start
}

private fun id3Size(bytes: ByteArray): Long? {
    if (bytes.size < 10 || String(bytes, 0, 3, Charsets.ISO_8859_1) != "ID3") return null
    if ((6..9).any { bytes[it] < 0 }) return null
    val size = (6..9).fold(0L) { sum, i -> (sum shl 7) or bytes[i].toLong() }
    return 10 + size + if (bytes[5].toInt() and 0x10 != 0) 10 else 0
}

/** One piece of coded audio and when it sounds. */
class CodedPiece(val bytes: ByteArray, val timeUs: Long)

/** The four bytes at the start of a Layer III frame. */
class Mp3Frame private constructor(
    val bitRate: Int,
    val sampleRate: Int,
    val samples: Int,
    val channels: Int,
    val length: Int,
    /** Where an encoder's information stands, after the start of the frame. */
    val infoAt: Int,
) {
    companion object {
        private val FIRST = intArrayOf(32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320)
        private val LATER = intArrayOf(8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)
        private val RATES = intArrayOf(44100, 48000, 32000)

        fun at(bytes: ByteArray, at: Int): Mp3Frame? {
            if (at < 0 || at + 4 > bytes.size) return null
            fun byte(i: Int) = bytes[at + i].toInt() and 0xFF
            if (byte(0) != 0xFF || byte(1) and 0xE6 != 0xE2) return null
            val version = byte(1) shr 3 and 3 // 3: MPEG-1, 2: MPEG-2, 0: MPEG-2.5
            val rate = byte(2) shr 4
            val frequency = byte(2) shr 2 and 3
            if (version == 1 || rate !in 1..14 || frequency == 3) return null
            val isFirst = version == 3
            val isMono = byte(3) shr 6 == 3
            val bitRate = (if (isFirst) FIRST else LATER)[rate - 1] * 1000
            val sampleRate = RATES[frequency] / (if (isFirst) 1 else if (version == 2) 2 else 4)
            val samples = if (isFirst) 1152 else 576
            val sideInfo = (if (isFirst) (if (isMono) 17 else 32) else if (isMono) 9 else 17) + if (byte(1) and 1 == 0) 2 else 0
            return Mp3Frame(
                bitRate,
                sampleRate,
                samples,
                if (isMono) 1 else 2,
                samples / 8 * bitRate / sampleRate + (byte(2) shr 1 and 1),
                4 + sideInfo,
            )
        }
    }
}

/**
 * The frames of an MP3 at the PLAYER's time (design D2, "The player's clock"). Android's own `MediaExtractor`
 * is not used here: it finds a time by a coarse table in the header, which is minutes off in a long file. The
 * player (ExoPlayer) works it out from the constant rate, and so does this. With a variable rate the player uses
 * the header's table and its clock is off by more the longer the file is, so only a short one is used; there the
 * frames are counted. The limits are those of the iPhone (`PlayerClock.swift`), where they were measured.
 */
class Mp3Sound private constructor(
    private val file: FileBytes,
    private val first: Long,
    val frame: Mp3Frame,
    private val isConstant: Boolean,
    /** Whether the player's time can be trusted. */
    val isClockTrusted: Boolean,
) {
    val seconds: Double? get() = if (isConstant) (file.size - first) * 8.0 / frame.bitRate else null

    /**
     * The frames from [fromUs] to [toUs]. The first ones are earlier: a frame can use bytes of those before it,
     * so the decoder needs a start; what sounds before [fromUs] is dropped after decoding.
     */
    fun pieces(fromUs: Long, toUs: Long): Sequence<CodedPiece> = sequence {
        val frameUs = frame.samples * 1_000_000.0 / frame.sampleRate
        var at = first
        var index = 0L
        if (isConstant) {
            val wanted = maxOf(0L, (fromUs / frameUs).toLong() - LEAD)
            val near = first + (wanted * frame.samples / 8.0 * frame.bitRate / frame.sampleRate).toLong()
            at = if (wanted == 0L) first else firstFrame(file, maxOf(first, near - frame.length)) ?: return@sequence
            index = Math.round((at - first) * 8.0 / frame.bitRate * frame.sampleRate / frame.samples)
        }
        val skipTo = if (isConstant) 0L else maxOf(0L, (fromUs / frameUs).toLong() - LEAD)
        var block = ByteArray(0)
        var blockAt = at
        while (index * frameUs < toUs) {
            var here = (at - blockAt).toInt()
            if (here + MAX_FRAME > block.size) {
                block = file.read(at, BLOCK)
                blockAt = at
                here = 0
            }
            val next = Mp3Frame.at(block, here) ?: return@sequence
            if (here + next.length > block.size) return@sequence
            if (index >= skipTo) yield(CodedPiece(block.copyOfRange(here, here + next.length), (index * frameUs).toLong()))
            at += next.length
            index++
        }
    }

    companion object {
        /** The longest file with a variable rate that is trusted, in seconds. */
        const val LONGEST_VARIABLE = 420.0

        /** How much of the audio is looked at: over ten seconds at any usual rate. */
        private const val LOOKED = 256 * 1024
        private const val FEWEST = 200
        private const val PADDING = 64 * 1024
        private const val BLOCK = 64 * 1024
        private const val MAX_FRAME = 2048
        private const val LEAD = 10

        /** The first of three frames in a row at or after [from], or null. */
        fun firstFrame(file: FileBytes, from: Long): Long? {
            val bytes = file.read(from, PADDING)
            return bytes.indices.firstOrNull { startsAt(bytes, it) }?.let { from + it }
        }

        private fun startsAt(bytes: ByteArray, at: Int): Boolean {
            val one = Mp3Frame.at(bytes, at) ?: return false
            val two = Mp3Frame.at(bytes, at + one.length) ?: return false
            return Mp3Frame.at(bytes, at + one.length + two.length) != null
        }

        /** The MP3 whose audio begins at [start] in [file], or null when there is none. */
        fun of(file: FileBytes, start: Long): Mp3Sound? {
            val begin = firstFrame(file, start) ?: return null
            val bytes = file.read(begin, LOOKED)
            val isWhole = begin + bytes.size >= file.size
            val head = Mp3Frame.at(bytes, 0) ?: return null
            fun name(at: Int) = if (at + 4 <= bytes.size) String(bytes, at, 4, Charsets.ISO_8859_1) else ""
            val info = name(head.infoAt)
            val hasInfo = info == "Xing" || info == "Info"
            val isVbri = name(36) == "VBRI"
            var at = if (hasInfo || isVbri) head.length else 0
            val first = begin + at
            val frame = Mp3Frame.at(bytes, at) ?: return null
            var count = 0
            val rates = HashSet<Int>()
            while (true) {
                val next = Mp3Frame.at(bytes, at) ?: break
                rates += next.bitRate
                count++
                at += next.length
            }
            val isVariable = isVbri || info == "Xing" || rates.size > 1
            if (!isVariable) return Mp3Sound(file, first, frame, true, count >= FEWEST || isWhole)
            val seconds = if (hasInfo) secondsOf(bytes, head) else null
            return Mp3Sound(file, first, frame, false, seconds != null && seconds <= LONGEST_VARIABLE)
        }

        /** The length the header gives, when it also has the table the player needs. */
        private fun secondsOf(bytes: ByteArray, head: Mp3Frame): Double? {
            val at = head.infoAt
            if (bytes.size < at + 12 || bytes[at + 7].toInt() and 0b101 != 0b101) return null
            val frames = (8..11).fold(0L) { sum, i -> (sum shl 8) or (bytes[at + i].toLong() and 0xFF) }
            return if (frames > 0) frames * head.samples.toDouble() / head.sampleRate else null
        }
    }
}
