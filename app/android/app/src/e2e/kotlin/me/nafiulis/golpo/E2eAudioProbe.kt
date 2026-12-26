package me.nafiulis.golpo

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.ryanheise.audioservice.AudioServicePlugin
import com.ryanheise.just_audio.JustAudioPlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy

/**
 * DEVICE-TEST COPY ONLY (src/e2e, `make e2e-android`, journey `plugin-isolation`). Reads from the app's one
 * real ExoPlayer what just_audio does not pass on:
 *
 * - its position as the playback thread last reported it, together with the monotonic clock (just_audio's
 *   Dart position is computed from the wall clock between events and goes on through a gap);
 * - how often the audio output ran empty while playing (`AnalyticsListener.onAudioUnderrun`).
 *
 * `stall` blocks the player's own playback thread, so the journey can show that a real gap is seen.
 *
 * Reflection, because just_audio keeps its player private and media3 is not on the app's compile
 * classpath. Any mismatch is an error to the journey, which then fails: never a silent "no gaps".
 *
 * Channel `me.nafiulis.golpo/e2e_audio_probe`: `attach`, `sample`, `stall` (milliseconds). ExoPlayer is
 * called on the main thread, as it demands.
 */
internal class E2eAudioProbe private constructor(private val engine: FlutterEngine) {
    private val playerType = Class.forName("androidx.media3.common.Player")
    private val exoPlayerType = Class.forName("androidx.media3.exoplayer.ExoPlayer")
    private var player: Any? = null
    private var underruns = 0

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            result.success(answer(call))
        } catch (e: InvocationTargetException) {
            result.error("probe", "${call.method}: ${e.targetException}", null)
        } catch (e: Exception) {
            result.error("probe", "${call.method}: $e", null)
        }
    }

    /**
     * What goes back to Dart. The type is on purpose: a map or null, so the compiler refuses the `Unit` of a
     * method that answers nothing, which the channel's codec cannot encode.
     */
    private fun answer(call: MethodCall): Map<String, Any>? {
        when (call.method) {
            "attach" -> attach()
            "sample" -> return sample()
            "stall" -> stall((call.arguments as Number).toLong())
            else -> throw IllegalArgumentException("no such method")
        }
        return null
    }

    private fun attach() {
        val plugin = checkNotNull(engine.plugins.get(JustAudioPlugin::class.java)) { "just_audio is not registered" }
        val players = field(field(plugin, "methodCallHandler"), "players") as Map<*, *>
        val found = field(checkNotNull(players.values.singleOrNull()) { "${players.size} players, not one" }, "player")
        val listenerType = Class.forName("androidx.media3.exoplayer.analytics.AnalyticsListener")
        val listener = Proxy.newProxyInstance(listenerType.classLoader, arrayOf(listenerType)) { self, method, args ->
            when (method.name) {
                "onAudioUnderrun" -> {
                    underruns++
                    null
                }
                "hashCode" -> System.identityHashCode(self)
                "equals" -> self === args?.get(0)
                "toString" -> "E2eAudioProbe"
                else -> null
            }
        }
        exoPlayerType.getMethod("addAnalyticsListener", listenerType).invoke(found, listener)
        underruns = 0
        player = found
    }

    private fun sample(): Map<String, Any> {
        val from = checkNotNull(player) { "not attached" }
        val positionMs = playerType.getMethod("getCurrentPosition").invoke(from) as Long
        return mapOf(
            "clockUs" to System.nanoTime() / 1000,
            "positionUs" to positionMs * 1000,
            "underruns" to underruns,
            "playing" to (playerType.getMethod("isPlaying").invoke(from) as Boolean),
        )
    }

    private fun stall(ms: Long) {
        val looper = exoPlayerType.getMethod("getPlaybackLooper").invoke(checkNotNull(player) { "not attached" })
        Handler(looper as Looper).post { SystemClock.sleep(ms) }
    }

    private fun field(from: Any, name: String): Any {
        val field = from.javaClass.getDeclaredField(name)
        field.isAccessible = true
        return checkNotNull(field.get(from)) { "$name is null" }
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/e2e_audio_probe"
        private var probe: E2eAudioProbe? = null

        /** Registers the channel on the app's one engine, once. */
        fun register() {
            val engine = FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId()) ?: return
            if (probe?.engine === engine) return
            probe = E2eAudioProbe(engine).also {
                MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler(it::onCall)
            }
        }
    }
}
