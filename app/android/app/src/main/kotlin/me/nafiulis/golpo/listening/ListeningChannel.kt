package me.nafiulis.golpo.listening

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The Android side of "Find the place by listening" (locate-by-listening design D6). Channel `golpo/listening`,
 * the same as `ListeningChannel.swift`, and `offered`:
 *
 * - `offered`: whether this Android can have the feature at all (13 and later). Without it Settings has no switch.
 * - `support(language)`: a [SpeechSupport]. Asks nothing and loads nothing.
 * - `prepare(language, mayAskForMicrophone)`: `{support, cause, system}` after ONE step: Android's question about
 *   the microphone when the permission is missing and `mayAskForMicrophone` is true, or else the loading of language
 *   data. Only the switch in Settings sends true, after Golpo's explanation was answered with yes.
 * - `recognise(id, location, startMs, endMs, language)`: `{words: [{text}], system}`, `{failure, cause, system}` or
 *   `{cancelled}`, with `audio` and `times`. No word has a time (see [AndroidSpeechEngine]).
 * - `cancel(id)`, `load()`: `{lowPower, hot}`.
 * - `facts(language)`: names and numbers for a test; `read` is how long the last recognition took to read (`520ms`), or
 *   `no`, and `misses` how many in a row did not read in time.
 *
 * It lives as long as [activity] is attached to the engine: a question needs a window, and nothing is recognised
 * when the app is not seen ([onSeen]).
 */
class ListeningChannel private constructor(private val activity: Activity, private val channel: MethodChannel) :
    MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val app = activity.applicationContext
    private val later = MainThreadLater(main)
    private val marks = StoredDeviceMarks(app)
    private var question: ((Boolean?) -> Unit)? = null
    private var read: String? = null
    private var isSeen = true

    private val engines: () -> SpeechEngine = {
        check(Build.VERSION.SDK_INT >= ListeningDesk.FIRST_SDK)
        AndroidSpeechEngine(app)
    }
    private val desk = ListeningDesk(AndroidDeviceFacts(app), marks, engines, later, ::ask)
    private val listener = WindowListener(desk, AndroidWindowCutter(app, main), later) { language, sound, done ->
        check(Build.VERSION.SDK_INT >= ListeningDesk.FIRST_SDK)
        read = "no"
        WindowRun(
            language,
            sound,
            engines,
            { AndroidSoundPipe() },
            AndroidRecordings(app, main),
            marks,
            later,
            { Thread(it, "golpo-listening").start() },
            { read = "${it}ms" },
            done,
        )
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val language = call.argument<String>("language") ?: ""
        when (call.method) {
            "offered" -> result.success(desk.isOffered)
            "support" -> desk.support(language) { result.success(it.wire) }
            "prepare" -> desk.prepare(language, call.argument<Boolean>("mayAskForMicrophone") ?: false) { support, cause ->
                val wire = hashMapOf<String, Any>("support" to support.wire)
                cause?.let { wire += mapOf("cause" to it, "system" to SYSTEM_NAME) }
                result.success(wire)
            }
            "recognise" -> {
                val window = SpeechWindow.of(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                if (window == null) {
                    result.success(wireOf(WindowOutcome.Failure(WindowFailure.FAILED, "bad-request"), null, StepTimes()))
                } else if (!isSeen) {
                    result.success(wireOf(WindowOutcome.Cancelled, null, StepTimes()))
                } else {
                    listener.recognise(window) { result.success(wireOf(it.outcome, it.audio, it.times)) }
                }
            }
            "cancel" -> {
                call.argument<Int>("id")?.let(listener::cancel)
                result.success(null)
            }
            "load" -> result.success(load())
            "facts" -> facts(language, result)
            else -> result.notImplemented()
        }
    }

    private fun load(): Map<String, Any> {
        val power = app.getSystemService(PowerManager::class.java)
        val isHot = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && power.currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE
        return mapOf("lowPower" to power.isPowerSaveMode, "hot" to isHot)
    }

    private fun facts(language: String, result: MethodChannel.Result) = desk.support(language) { support ->
        val facts = hashMapOf<String, Any>(
            "system" to SYSTEM_NAME,
            "language" to language,
            "status" to support.wire,
            "limit" to "${WindowRun.READ_LIMIT_MS}ms",
            "misses" to "${marks.unread}",
        )
        read?.let { facts["read"] = it }
        marks.risk?.let { facts["risk"] = it }
        result.success(listOf(facts))
    }

    private fun ask(done: (Boolean?) -> Unit) {
        if (question != null) return done(null)
        question = done
        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_CODE)
    }

    /** The result of [Activity.requestPermissions]; true when it was ours. */
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val asked = question
        question = null
        asked?.invoke(grantResults.firstOrNull()?.let { it == PackageManager.PERMISSION_GRANTED })
        return true
    }

    /** Whether the app is seen: nothing is recognised in the background. */
    fun onSeen(seen: Boolean) {
        isSeen = seen
        if (!seen) listener.cancelAll()
    }

    /** The activity leaves the engine. */
    fun detach() {
        listener.cancelAll()
        question?.let {
            question = null
            it(null)
        }
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL = "golpo/listening"
        private const val REQUEST_CODE = 402

        fun register(messenger: BinaryMessenger, activity: Activity): ListeningChannel {
            val channel = MethodChannel(messenger, CHANNEL)
            return ListeningChannel(activity, channel).also(channel::setMethodCallHandler)
        }
    }
}
