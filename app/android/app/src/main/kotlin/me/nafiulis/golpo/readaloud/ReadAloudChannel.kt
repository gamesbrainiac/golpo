package me.nafiulis.golpo.readaloud

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import me.nafiulis.golpo.listening.MainThreadLater

/**
 * Reads a summary aloud with the speech service of Android (add-book-summaries design D10). Channel
 * `me.nafiulis.golpo/read_aloud`, the same as `ReadAloudChannel.swift`:
 *
 * - `speak(id, language, pieces)`: answers when it is over, with a [ReadingEnd]. It ends the reading before it.
 * - `stop(id)`: ends that reading; another id does nothing.
 *
 * Dart pauses the book and asks for the audio focus first; the service itself does neither. No piece may be longer
 * than `TextToSpeech.getMaxSpeechInputLength()` (4,000), and Dart cuts them far shorter.
 *
 * It reads only while the app is seen ([onSeen]): the book is paused, so Golpo has no foreground service, and Android
 * would refuse to start one from the background when the book is to go on. The screen therefore stays on while it
 * reads, and leaving the app ends the reading at once, while Android still lets the book go on.
 */
class ReadAloudChannel private constructor(private val activity: Activity, private val channel: MethodChannel) :
    MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private var running: Pair<Int, ReadAloudRun>? = null
    private var isSeen = true

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "speak" -> speak(call, result)
            "stop" -> {
                if (call.argument<Int>("id") == running?.first) stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        stop()
        val id = call.argument<Int>("id")
        val language = call.argument<String>("language")
        val pieces = call.argument<List<String>>("pieces")
        if (id == null || language == null || pieces == null) return result.success(ReadingEnd.FAILED.wire)
        if (!isSeen) return result.success(ReadingEnd.STOPPED.wire)
        val engine = AndroidVoiceEngine(activity.applicationContext, main)
        val run = ReadAloudRun(pieces, language, Locale.getDefault(), engine, MainThreadLater(main)) { end ->
            running = null
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            result.success(end.wire)
        }
        running = id to run
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        run.begin()
    }

    private fun stop() {
        running?.second?.stop()
    }

    /** Whether the app is seen. */
    fun onSeen(seen: Boolean) {
        isSeen = seen
        if (!seen) stop()
    }

    /** The activity leaves the engine. */
    fun detach() {
        stop()
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/read_aloud"

        fun register(messenger: BinaryMessenger, activity: Activity): ReadAloudChannel {
            val channel = MethodChannel(messenger, CHANNEL)
            return ReadAloudChannel(activity, channel).also(channel::setMethodCallHandler)
        }
    }
}

/** [TextToSpeech] with the service that the user chose in the system settings. */
private class AndroidVoiceEngine(private val context: Context, private val main: Handler) : VoiceEngine {
    private var tts: TextToSpeech? = null

    override fun open(done: (ReadingEnd?) -> Unit) {
        // Without a service this calls back before the constructor returns, so the answer waits for the next turn.
        tts = TextToSpeech(context) { status ->
            main.post {
                done(
                    when {
                        status == TextToSpeech.SUCCESS -> null
                        tts?.engines.isNullOrEmpty() -> ReadingEnd.NO_VOICE
                        else -> ReadingEnd.FAILED
                    },
                )
            }
        }
    }

    // A service may answer null, and some throw.
    private fun offered() = runCatching { tts?.voices }.getOrNull().orEmpty().filterNotNull()

    override fun voices(): List<VoiceFacts> = offered().map {
        VoiceFacts(
            name = it.name,
            locale = it.locale,
            quality = it.quality,
            needsNetwork = it.isNetworkConnectionRequired,
            isInstalled = TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty(),
        )
    }

    override val chosen: String? get() = runCatching { tts?.defaultVoice?.name }.getOrNull()

    override fun speak(voice: String, pieces: List<String>, done: (ReadingEnd) -> Unit): Boolean {
        val tts = tts ?: return false
        val found = offered().firstOrNull { it.name == voice } ?: return false
        if (tts.setVoice(found) != TextToSpeech.SUCCESS) return false
        tts.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
        )
        val last = "${pieces.lastIndex}"
        tts.setOnUtteranceProgressListener(
            object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) = Unit

                override fun onDone(utteranceId: String?) {
                    if (utteranceId == last) main.post { done(ReadingEnd.FINISHED) }
                }

                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                    main.post { done(ReadingEnd.STOPPED) }
                }

                @Deprecated("Android calls the other one")
                override fun onError(utteranceId: String?) = onError(utteranceId, TextToSpeech.ERROR)

                override fun onError(utteranceId: String?, errorCode: Int) {
                    val noData = errorCode == TextToSpeech.ERROR_NOT_INSTALLED_YET
                    main.post { done(if (noData) ReadingEnd.NO_VOICE else ReadingEnd.FAILED) }
                }
            },
        )
        return pieces.withIndex().all { (i, piece) ->
            tts.speak(piece, TextToSpeech.QUEUE_ADD, null, "$i") == TextToSpeech.SUCCESS
        }
    }

    override val isSpeaking: Boolean get() = tts?.isSpeaking ?: false

    override fun close() {
        tts?.stop()
        tts?.shutdown()
        tts = null
    }
}
