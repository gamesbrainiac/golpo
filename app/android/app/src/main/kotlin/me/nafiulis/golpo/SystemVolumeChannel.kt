package me.nafiulis.golpo

import android.content.Context
import android.media.AudioManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The system media volume for the "Play on" picker (task 7.4). Channel
 * `me.nafiulis.golpo/system_volume`:
 *
 * - `get`: the music stream volume from 0.0 to 1.0.
 * - `set` (`volume`, 0.0 to 1.0): sets the music stream volume; answers null.
 *
 * It is the volume the hardware buttons change, so the picker follows them.
 * It needs no activity: [GolpoApplication] registers it on every engine
 * (PLY-606).
 */
class SystemVolumeChannel private constructor(context: Context) :
    MethodChannel.MethodCallHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "get" -> {
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                val now = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
                result.success(if (max <= 0) 0.0 else now.toDouble() / max)
            }
            "set" -> {
                val volume = (call.argument<Double>("volume") ?: 0.0).coerceIn(0.0, 1.0)
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                audio.setStreamVolume(
                    AudioManager.STREAM_MUSIC,
                    Math.round(volume * max).toInt(),
                    0,
                )
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/system_volume"

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(SystemVolumeChannel(context))
        }
    }
}
