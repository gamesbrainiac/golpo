package me.nafiulis.golpo.listening

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecordingConfiguration
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.speech.ModelDownloadListener
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.annotation.RequiresApi
import java.io.IOException

// The Android side of ListeningPorts.kt. Nothing here logs, writes a file or uses the network.

class AndroidDeviceFacts(private val context: Context) : DeviceFacts {
    override val sdk: Int = Build.VERSION.SDK_INT

    override fun hasOnDeviceRecogniser(): Boolean =
        Build.VERSION.SDK_INT >= ListeningDesk.FIRST_SDK && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    override fun mayRecord(): Boolean =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
}

/** In a file of its own that no backup takes (res/xml/backup_rules.xml, data_extraction_rules.xml). */
class StoredDeviceMarks(private val stored: SharedPreferences) : DeviceMarks {
    constructor(context: Context) : this(context.getSharedPreferences(FILE, Context.MODE_PRIVATE))

    override var risk: String?
        get() = stored.getString("risk", null)
        set(value) = stored.edit().putString("risk", value).apply()

    override var refused: Boolean
        get() = stored.getBoolean("refused", false)
        set(value) = stored.edit().putBoolean("refused", value).apply()

    override var disturbed: Int
        get() = stored.getInt("disturbed", 0)
        set(value) = stored.edit().putInt("disturbed", value).apply()

    override var unread: Int
        get() = stored.getInt("unread", 0)
        set(value) = stored.edit().putInt("unread", value).apply()

    private companion object {
        const val FILE = "golpo_listening"
    }
}

class MainThreadLater(private val main: Handler) : Later {
    override val nowMs: Long get() = SystemClock.elapsedRealtime()

    override fun after(ms: Long, run: () -> Unit): () -> Unit {
        val call = Runnable { run() }
        main.postDelayed(call, ms)
        return { main.removeCallbacks(call) }
    }
}

class AndroidRecordings(context: Context, private val main: Handler) : Recordings {
    private val audio = context.getSystemService(AudioManager::class.java)
    private var callback: AudioManager.AudioRecordingCallback? = null

    override fun active(): Set<Int> = sessions(audio.activeRecordingConfigurations)

    override fun watch(changed: (Set<Int>) -> Unit) {
        unwatch()
        val next = object : AudioManager.AudioRecordingCallback() {
            override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) = changed(sessions(configs))
        }
        callback = next
        audio.registerAudioRecordingCallback(next, main)
    }

    override fun unwatch() {
        callback?.let(audio::unregisterAudioRecordingCallback)
        callback = null
    }

    private fun sessions(configs: List<AudioRecordingConfiguration>) = configs.mapTo(HashSet()) { it.clientAudioSessionId }
}

/**
 * A pipe made as small as it can be useful, so that little sound is under way unread. The writing end never waits:
 * a recogniser that reads nothing cannot hold a thread.
 */
@RequiresApi(ListeningDesk.FIRST_SDK)
class AndroidSoundPipe : SoundPipe {
    private val lock = Any()
    private var reading: ParcelFileDescriptor?
    private var writing: ParcelFileDescriptor?
    override val capacity: Int

    init {
        val ends = ParcelFileDescriptor.createPipe()
        reading = ends[0]
        writing = ends[1]
        try {
            val end = ends[1].fileDescriptor
            capacity = Os.fcntlInt(end, SET_PIPE_SIZE, WANTED)
            Os.fcntlInt(end, OsConstants.F_SETFL, OsConstants.O_WRONLY or OsConstants.O_NONBLOCK)
        } catch (e: ErrnoException) {
            close()
            throw IOException("pipe", e)
        }
    }

    /** For the recogniser's intent, which takes a copy of it. */
    val readEnd: ParcelFileDescriptor get() = synchronized(lock) { reading } ?: throw IOException("closed")

    override fun write(bytes: ByteArray, offset: Int, length: Int): Int = synchronized(lock) {
        val end = writing ?: throw IOException("closed")
        try {
            Os.write(end.fileDescriptor, bytes, offset, length)
        } catch (e: ErrnoException) {
            if (e.errno == OsConstants.EAGAIN || e.errno == OsConstants.EINTR) 0 else throw IOException("pipe", e)
        }
    }

    override fun handedOver() = synchronized(lock) {
        reading?.closeQuietly()
        reading = null
    }

    override fun closeWriting() = synchronized(lock) {
        writing?.closeQuietly()
        writing = null
    }

    override fun close() {
        handedOver()
        closeWriting()
    }

    private fun ParcelFileDescriptor.closeQuietly() {
        try {
            close()
        } catch (_: IOException) {
            // Closed is closed.
        }
    }

    private companion object {
        /** F_SETPIPE_SZ of Linux; it answers the size it really gave. */
        const val SET_PIPE_SIZE = 1031

        /** Half a second of sound: four small pages, or one of a device with large ones. */
        const val WANTED = 16 * 1024
    }
}

/**
 * The recogniser that Android runs on the device. The factory that may use a server is never called; a test
 * (ListeningSourcesTest) reads these files for it.
 */
@RequiresApi(ListeningDesk.FIRST_SDK)
class AndroidSpeechEngine(private val context: Context) : SpeechEngine {
    private var recogniser: SpeechRecognizer? = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
    private val handler = Handler(context.mainLooper)
    private val main = context.mainExecutor

    override fun languages(language: String, done: (SpeechLanguages) -> Unit) {
        val asked = recogniser ?: return
        asked.checkRecognitionSupport(
            intent(language),
            main,
            object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) = done(
                    SpeechLanguages(
                        support.installedOnDeviceLanguages,
                        support.pendingOnDeviceLanguages,
                        support.supportedOnDeviceLanguages,
                    ),
                )

                override fun onError(error: Int) = done(SpeechLanguages(error = error))
            },
        )
    }

    override fun load(language: String, done: (String?) -> Unit) {
        val asked = recogniser ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // Android 13 does not say how it goes: look now and then until the language is there.
            asked.triggerModelDownload(intent(language))
            return lookFor(language, done)
        }
        asked.triggerModelDownload(
            intent(language),
            main,
            object : ModelDownloadListener {
                override fun onProgress(completedPercent: Int) = Unit
                override fun onSuccess() = done(null)
                override fun onScheduled() = done("scheduled")
                override fun onError(error: Int) = done("$SYSTEM_NAME $error")
            },
        )
    }

    private fun lookFor(language: String, done: (String?) -> Unit) {
        languages(language) { now ->
            if (now.installed.any { it.equals(language, ignoreCase = true) }) return@languages done(null)
            handler.postDelayed({ lookFor(language, done) }, LOOK_AGAIN_MS)
        }
    }

    override fun start(language: String, pipe: SoundPipe, listener: SpeechListener) {
        val used = recogniser ?: return
        used.setRecognitionListener(
            object : RecognitionListener {
                private fun take(results: Bundle?) {
                    results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let(listener::heard)
                }

                override fun onSegmentResults(segmentResults: Bundle) = take(segmentResults)
                override fun onEndOfSegmentedSession() = listener.ended()

                override fun onResults(results: Bundle?) {
                    take(results)
                    listener.ended()
                }

                override fun onError(error: Int) = listener.failed(error)
                override fun onReadyForSpeech(params: Bundle?) = Unit
                override fun onBeginningOfSpeech() = Unit
                override fun onRmsChanged(rmsdB: Float) = Unit
                override fun onBufferReceived(buffer: ByteArray?) = Unit
                override fun onEndOfSpeech() = Unit
                override fun onPartialResults(partialResults: Bundle?) = Unit
                override fun onEvent(eventType: Int, params: Bundle?) = Unit
            },
        )
        used.startListening(
            intent(language)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, (pipe as AndroidSoundPipe).readEnd)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SoundFeed.RATE)
                .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE),
        )
    }

    override fun end() {
        val used = recogniser ?: return
        recogniser = null
        used.cancel()
        used.destroy()
    }

    /**
     * What the trial on the owner's tablet asked for. Word times (Android 14) are not asked for: nobody has seen yet
     * what they count from when the sound comes at three times its speed, and a wrong time is a wrong place. Without
     * them the end of the window counts (design D4).
     */
    private fun intent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)

    private companion object {
        const val LOOK_AGAIN_MS = 2_000L
    }
}
