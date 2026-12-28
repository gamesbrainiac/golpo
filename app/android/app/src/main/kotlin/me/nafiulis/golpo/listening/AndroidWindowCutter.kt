package me.nafiulis.golpo.listening

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Handler
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.FileNotFoundException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/**
 * Cuts a window out of the book's own file and decodes it (locate-by-listening design D2 and D6): a path, or the
 * `content:` address of a linked file, opened for reading as the player does. The sound stays in memory.
 *
 * The time must be the player's. MP4, WAV and FLAC know where each piece of sound is, and `MediaExtractor` goes by
 * that. MP3 is read by [Mp3Sound]. Ogg and what is not known are refused, as on the iPhone: nobody has measured the
 * player's clock in them.
 */
class AndroidWindowCutter(private val context: Context, private val main: Handler) : WindowCutter {
    private class Refused(val reason: WindowFailure, val why: String) : Exception()

    override fun cut(window: SpeechWindow, isCancelled: () -> Boolean, done: (CutSound) -> Unit) {
        // WindowListener asks for one at a time.
        thread(name = "golpo-listening-cut") {
            var facts: AudioFacts? = null
            val cut = try {
                val began = SystemClock.elapsedRealtime()
                open(window.location).use { file ->
                    val bytes = OpenFile(file)
                    val (kind, start) = kindOf(bytes)
                    facts = AudioFacts(kind = kind.wire, megabytes = AudioFacts.rounded(bytes.size / 1e6))
                    val sound = MonoSound(window.startMs * 1000, window.endMs * 1000)
                    when (kind) {
                        AudioKind.MP3 -> {
                            val mp3 = Mp3Sound.of(bytes, start) ?: throw Refused(WindowFailure.AUDIO_UNREADABLE, "no-frames")
                            facts = facts?.copy(
                                codec = "mp3",
                                rate = mp3.frame.sampleRate,
                                channels = mp3.frame.channels,
                                minutes = mp3.seconds?.let { AudioFacts.rounded(it / 60) },
                                openMs = (SystemClock.elapsedRealtime() - began).toInt(),
                            )
                            if (!mp3.isClockTrusted) throw Refused(WindowFailure.CLOCK_UNCERTAIN, "variable-rate")
                            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_MPEG, mp3.frame.sampleRate, mp3.frame.channels)
                            decode(format, mp3.pieces(window.startMs * 1000, window.endMs * 1000).iterator(), sound, window, isCancelled)
                        }
                        AudioKind.MP4, AudioKind.WAV, AudioKind.FLAC -> {
                            val extractor = MediaExtractor()
                            try {
                                extractor.setDataSource(file.fileDescriptor)
                                val track = (0 until extractor.trackCount).firstOrNull { mimeOf(extractor.getTrackFormat(it)).startsWith("audio/") }
                                    ?: throw Refused(WindowFailure.AUDIO_UNREADABLE, "no-audio-track")
                                val format = extractor.getTrackFormat(track)
                                facts = facts?.copy(
                                    codec = codecName(mimeOf(format)),
                                    rate = format.number(MediaFormat.KEY_SAMPLE_RATE),
                                    channels = format.number(MediaFormat.KEY_CHANNEL_COUNT),
                                    minutes = if (format.containsKey(MediaFormat.KEY_DURATION)) AudioFacts.rounded(format.getLong(MediaFormat.KEY_DURATION) / 6e7) else null,
                                    openMs = (SystemClock.elapsedRealtime() - began).toInt(),
                                )
                                extractor.selectTrack(track)
                                extractor.seekTo(maxOf(0, window.startMs * 1000 - LEAD_US), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                                decode(format, piecesOf(extractor, format), sound, window, isCancelled)
                            } finally {
                                extractor.release()
                            }
                        }
                        AudioKind.OGG, AudioKind.UNKNOWN -> throw Refused(WindowFailure.CLOCK_UNCERTAIN, "kind-${kind.wire}")
                    }
                    facts = facts?.copy(ms = sound.milliseconds)
                    if (sound.milliseconds < SHORTEST_MS && !isCancelled()) throw Refused(WindowFailure.AUDIO_UNREADABLE, "no-sound")
                    CutSound(sound.pcm16k(), null, facts)
                }
            } catch (e: Refused) {
                CutSound(null, WindowOutcome.Failure(e.reason, e.why), facts)
            } catch (e: Exception) {
                // The class alone: a message can hold the path.
                CutSound(null, WindowOutcome.Failure(WindowFailure.AUDIO_UNREADABLE, "cut.${e.javaClass.simpleName}"), facts)
            }
            main.post { done(cut) }
        }
    }

    private fun open(location: String): ParcelFileDescriptor {
        try {
            val file = if (location.startsWith("content:")) {
                val uri = Uri.parse(location)
                // A provider of another app may fetch the file from the internet first.
                if (uri.authority !in ON_DEVICE) throw Refused(WindowFailure.AUDIO_NOT_ON_DEVICE, "other-provider")
                context.contentResolver.openFileDescriptor(uri, "r")
            } else {
                ParcelFileDescriptor.open(File(location), ParcelFileDescriptor.MODE_READ_ONLY)
            } ?: throw Refused(WindowFailure.AUDIO_NOT_ON_DEVICE, "no-file")
            if (!OsConstants.S_ISREG(Os.fstat(file.fileDescriptor).st_mode)) {
                file.close()
                throw Refused(WindowFailure.AUDIO_NOT_ON_DEVICE, "no-plain-file")
            }
            return file
        } catch (_: FileNotFoundException) {
            throw Refused(WindowFailure.AUDIO_NOT_ON_DEVICE, "no-file")
        } catch (_: SecurityException) {
            throw Refused(WindowFailure.AUDIO_NOT_ON_DEVICE, "no-access")
        }
    }

    private class OpenFile(private val file: ParcelFileDescriptor) : FileBytes {
        override val size: Long = Os.fstat(file.fileDescriptor).st_size

        override fun read(at: Long, count: Int): ByteArray {
            val bytes = ByteArray(minOf(count.toLong(), maxOf(0, size - at)).toInt())
            var got = 0
            while (got < bytes.size) {
                val n = Os.pread(file.fileDescriptor, bytes, got, bytes.size - got, at + got)
                if (n <= 0) return bytes.copyOf(got)
                got += n
            }
            return bytes
        }
    }

    private fun piecesOf(extractor: MediaExtractor, format: MediaFormat): Iterator<CodedPiece> = iterator {
        val most = format.number(MediaFormat.KEY_MAX_INPUT_SIZE) ?: 0
        val buffer = ByteBuffer.allocate(most.coerceIn(256 * 1024, 4 * 1024 * 1024))
        while (true) {
            buffer.clear()
            val n = extractor.readSampleData(buffer, 0)
            if (n < 0) return@iterator
            val bytes = ByteArray(n)
            buffer.position(0)
            buffer.get(bytes)
            yield(CodedPiece(bytes, extractor.sampleTime))
            extractor.advance()
        }
    }

    /** Decodes [pieces] into [sound] until the end of [window]. */
    private fun decode(format: MediaFormat, pieces: Iterator<CodedPiece>, sound: MonoSound, window: SpeechWindow, isCancelled: () -> Boolean) {
        val endUs = window.endMs * 1000
        val codec = MediaCodec.createDecoderByType(mimeOf(format))
        try {
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var out = codec.outputFormat
            var isFed = false
            val giveUp = SystemClock.elapsedRealtime() + LIMIT_MS
            while (!isCancelled()) {
                if (SystemClock.elapsedRealtime() > giveUp) throw Refused(WindowFailure.AUDIO_UNREADABLE, "decoder-too-slow")
                if (!isFed) {
                    val i = codec.dequeueInputBuffer(WAIT_US)
                    if (i >= 0) {
                        val piece = if (pieces.hasNext()) pieces.next().takeIf { it.timeUs < endUs + LEAD_US } else null
                        val buffer = codec.getInputBuffer(i)
                        if (piece == null || buffer == null) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            isFed = true
                        } else {
                            if (piece.bytes.size > buffer.capacity()) throw Refused(WindowFailure.AUDIO_UNREADABLE, "piece-too-large")
                            buffer.clear()
                            buffer.put(piece.bytes)
                            codec.queueInputBuffer(i, 0, piece.bytes.size, piece.timeUs, 0)
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, WAIT_US)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) out = codec.outputFormat
                if (o < 0) continue
                if (info.size > 0) codec.getOutputBuffer(o)?.let { take(it, info, out, sound) }
                codec.releaseOutputBuffer(o, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0 || info.presentationTimeUs >= endUs) return
            }
        } finally {
            codec.release()
        }
    }

    private fun take(buffer: ByteBuffer, info: MediaCodec.BufferInfo, format: MediaFormat, sound: MonoSound) {
        val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        buffer.position(info.offset)
        buffer.limit(info.offset + info.size)
        val bytes = buffer.slice().order(ByteOrder.nativeOrder())
        val (width, value) = when (format.number(MediaFormat.KEY_PCM_ENCODING) ?: AudioFormat.ENCODING_PCM_16BIT) {
            AudioFormat.ENCODING_PCM_16BIT -> 2 to { i: Int -> bytes.getShort(i * 2) / 32768f }
            AudioFormat.ENCODING_PCM_FLOAT -> 4 to { i: Int -> bytes.getFloat(i * 4) }
            AudioFormat.ENCODING_PCM_8BIT -> 1 to { i: Int -> ((bytes.get(i).toInt() and 0xFF) - 128) / 128f }
            else -> throw Refused(WindowFailure.AUDIO_UNREADABLE, "sample-format")
        }
        if (!sound.add(info.presentationTimeUs, rate, channels, info.size / (width * channels), value)) {
            throw Refused(WindowFailure.AUDIO_UNREADABLE, "rate-changed")
        }
    }

    private fun mimeOf(format: MediaFormat) = format.getString(MediaFormat.KEY_MIME) ?: ""

    private fun MediaFormat.number(key: String): Int? = if (containsKey(key)) getInteger(key) else null

    private fun codecName(mime: String) = when (mime) {
        MediaFormat.MIMETYPE_AUDIO_AAC -> "aac"
        MediaFormat.MIMETYPE_AUDIO_RAW -> "pcm"
        MediaFormat.MIMETYPE_AUDIO_MPEG -> "mp3"
        else -> mime.removePrefix("audio/")
    }

    private companion object {
        /** The providers of Android that hold files on the device itself. */
        val ON_DEVICE = setOf(
            "com.android.externalstorage.documents",
            "com.android.providers.downloads.documents",
            "com.android.providers.media.documents",
            "media",
        )

        /** Sound before the window that only the decoder needs. */
        const val LEAD_US = 200_000L
        const val WAIT_US = 10_000L
        const val LIMIT_MS = 10_000L

        /** Less sound than this is no window. */
        const val SHORTEST_MS = 500
    }
}
