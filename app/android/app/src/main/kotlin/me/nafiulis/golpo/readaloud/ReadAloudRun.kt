package me.nafiulis.golpo.readaloud

import java.util.Locale
import java.util.MissingResourceException
import me.nafiulis.golpo.listening.Later

// The rules of reading a summary aloud (add-book-summaries design D10). They name no Android class, so they are
// tested on a computer; ReadAloudChannel.kt has the real voice. A summary is private: never log a piece of it.

/** How a reading ended; Dart knows the [wire] names. */
enum class ReadingEnd(val wire: String) {
    FINISHED("finished"),
    STOPPED("stopped"),
    NO_VOICE("noVoice"),
    FAILED("failed"),
}

/** What the device says about one of its voices. */
data class VoiceFacts(
    val name: String,
    val locale: Locale,
    val quality: Int = 0,
    val needsNetwork: Boolean = false,
    val isInstalled: Boolean = true,
)

/** The speech service of the device. Everything is called on the main thread and calls back there. */
interface VoiceEngine {
    /** Connects; [done] gets null when it can speak, else why the reading ends. */
    fun open(done: (ReadingEnd?) -> Unit)

    fun voices(): List<VoiceFacts>

    /** The name of the voice that the user chose in the system settings, or null. */
    val chosen: String?

    /** Reads [pieces] in order; false when the service takes them not. */
    fun speak(voice: String, pieces: List<String>, done: (ReadingEnd) -> Unit): Boolean
    val isSpeaking: Boolean

    /** Silences it and gives the service back. */
    fun close()
}

/**
 * The voice for [language] (BCP 47): the one the user chose when it fits, else one of the wanted country, else the
 * best. Null when the device has none that works offline: a voice that needs the network sends the text to a server,
 * and Golpo never takes one.
 */
internal fun chooseVoice(voices: List<VoiceFacts>, language: String, chosen: String?, device: Locale): VoiceFacts? {
    val wanted = Locale.forLanguageTag(language)
    val spoken = wanted.spoken() ?: return null
    val country = wanted.land() ?: device.land().takeIf { device.spoken() == spoken }
    return voices
        .filter { !it.needsNetwork && it.isInstalled && it.locale.spoken() == spoken }
        .sortedWith(
            compareByDescending<VoiceFacts> { it.name == chosen && (wanted.land() ?: it.locale.land()) == it.locale.land() }
                .thenByDescending { country != null && it.locale.land() == country }
                .thenByDescending { it.quality }
                .thenBy { it.name },
        )
        .firstOrNull()
}

/** Three letters, because older services name their languages so ("eng", "USA"). */
private fun Locale.spoken(): String? = threeLetters(language) { isO3Language }

private fun Locale.land(): String? = threeLetters(country) { isO3Country }

private fun threeLetters(code: String, longer: () -> String): String? = try {
    (if (code.length == 3) code else longer()).lowercase(Locale.ROOT).ifEmpty { null }
} catch (_: MissingResourceException) {
    null
}

/** One reading. [done] gets its end once, after the service was given back. */
class ReadAloudRun(
    private val pieces: List<String>,
    private val language: String,
    private val device: Locale,
    private val engine: VoiceEngine,
    private val later: Later,
    private val done: (ReadingEnd) -> Unit,
) {
    private var isOver = false
    private var unwatch: (() -> Unit)? = null

    fun begin() {
        if (pieces.isEmpty()) return end(ReadingEnd.FINISHED)
        unwatch = later.after(OPEN_LIMIT_MS) { end(ReadingEnd.FAILED) }
        engine.open { problem -> if (!isOver) if (problem == null) speak() else end(problem) }
    }

    /** Harmless when it is over. */
    fun stop() = end(ReadingEnd.STOPPED)

    private fun speak() {
        val voice = chooseVoice(engine.voices(), language, engine.chosen, device) ?: return end(ReadingEnd.NO_VOICE)
        if (!engine.speak(voice.name, pieces, ::end)) return end(ReadingEnd.FAILED)
        if (!isOver) watch(misses = 0)
    }

    /** A service that dies says nothing any more, and the book would wait for ever. */
    private fun watch(misses: Int) {
        unwatch?.invoke()
        unwatch = later.after(WATCH_MS) {
            val silent = if (engine.isSpeaking) 0 else misses + 1
            if (silent >= MISSES) end(ReadingEnd.FAILED) else watch(silent)
        }
    }

    private fun end(how: ReadingEnd) {
        if (isOver) return
        isOver = true
        unwatch?.invoke()
        engine.close()
        done(how)
    }

    companion object {
        const val OPEN_LIMIT_MS = 10_000L
        const val WATCH_MS = 3_000L
        const val MISSES = 2
    }
}
