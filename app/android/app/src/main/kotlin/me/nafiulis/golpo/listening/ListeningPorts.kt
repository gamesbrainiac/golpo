package me.nafiulis.golpo.listening

// What the listening rules need of Android. The rules themselves (ListeningDesk, WindowRun, SoundFeed) name
// no Android class, so they are tested on a computer; AndroidSpeech.kt has the real ones. Everything but
// SoundPipe is called on the main thread and calls back there.

/** Facts of the device and of Golpo's permission, read now. */
interface DeviceFacts {
    val sdk: Int

    /** `SpeechRecognizer.isOnDeviceRecognitionAvailable`. */
    fun hasOnDeviceRecogniser(): Boolean
    fun mayRecord(): Boolean
}

/** What this device has to remember between starts. In no backup: it is about the device. */
interface DeviceMarks {
    /** Why listening is switched off here for good, or null. */
    var risk: String?

    /** Android's question was answered with no. */
    var refused: Boolean

    /** How many recognitions in a row were stopped because another app seemed to record. */
    var disturbed: Int

    /** How many recognitions in a row ended before the recogniser had read the pipe. */
    var unread: Int
}

/** The languages of the on-device recogniser, or the number of the error in place of them. */
data class SpeechLanguages(
    val installed: List<String> = emptyList(),
    val pending: List<String> = emptyList(),
    val loadable: List<String> = emptyList(),
    val error: Int? = null,
)

/** One on-device recogniser. It is used once and then ended. */
interface SpeechEngine {
    fun languages(language: String, done: (SpeechLanguages) -> Unit)

    /** Asks the system to load [language]; [done] gets null, or a cause that is safe to log. */
    fun load(language: String, done: (cause: String?) -> Unit)

    fun start(language: String, pipe: SoundPipe, listener: SpeechListener)

    /** Stops whatever runs and gives the recogniser back. Harmless twice. */
    fun end()
}

interface SpeechListener {
    /** A piece of the text. Never log it. */
    fun heard(text: String)
    fun ended()
    fun failed(error: Int)
}

/** The pipe the recogniser reads the sound from. Called from any thread. */
interface SoundPipe {
    /** How many bytes it takes before anybody reads. */
    val capacity: Int

    /** Writes what fits now and answers how much that was; never waits. Throws when it is closed. */
    fun write(bytes: ByteArray, offset: Int, length: Int): Int

    /** The recogniser has its own copy of the reading end: ours is closed. */
    fun handedOver()

    /** The sound is complete. */
    fun closeWriting()

    /** Closes both ends. */
    fun close()
}

/** The recordings of all apps, by the number of their audio session. */
interface Recordings {
    fun active(): Set<Int>
    fun watch(changed: (Set<Int>) -> Unit)
    fun unwatch()
}

/** Calls later, on the same thread. */
interface Later {
    val nowMs: Long

    /** Answers what takes the call back. */
    fun after(ms: Long, run: () -> Unit): () -> Unit
}
