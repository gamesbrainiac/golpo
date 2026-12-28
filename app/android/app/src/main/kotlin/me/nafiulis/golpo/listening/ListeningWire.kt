package me.nafiulis.golpo.listening

/** What the device can do for a language; the names of Dart's `SpeechSupport`. */
enum class SpeechSupport(val wire: String) {
    READY("ready"),
    NEEDS_DOWNLOAD("needsDownload"),
    NEEDS_PERMISSION("needsPermission"),
    PERMISSION_REFUSED("permissionRefused"),
    LANGUAGE_UNSUPPORTED("languageUnsupported"),
    DEVICE_UNSUPPORTED("deviceUnsupported"),

    /** A safeguard against the microphone has switched listening off on this device. */
    MICROPHONE_RISK("microphoneRisk"),
}

/** Why there is no result; the names of Dart's `SpeechWindowFailure`. */
enum class WindowFailure(val wire: String) {
    NOT_READY("notReady"),
    AUDIO_NOT_ON_DEVICE("audioNotOnDevice"),
    AUDIO_UNREADABLE("audioUnreadable"),
    CLOCK_UNCERTAIN("clockUncertain"),
    OTHER_RECORDING("otherRecording"),

    /** The recogniser had not begun to read in time: another try may go better. */
    NOT_STARTED("notStarted"),
    FAILED("failed"),
}

/** How a request ended. */
sealed interface WindowOutcome {
    /** Never log it. */
    class Words(val words: List<String>) : WindowOutcome {
        override fun toString() = "Words(${words.size})"
    }

    /** [cause] is a fixed word of ours, or a class name with a number: safe to log. */
    data class Failure(val reason: WindowFailure, val cause: String) : WindowOutcome

    data object Cancelled : WindowOutcome
}

/** Names and rounded numbers of an audio file (design D9b): nothing that tells which file it is. */
data class AudioFacts(
    val kind: String? = null,
    val codec: String? = null,
    val rate: Int? = null,
    val channels: Int? = null,
    val ms: Int? = null,
    val megabytes: Int? = null,
    val minutes: Int? = null,
    val openMs: Int? = null,
) {
    fun wire(): Map<String, Any> = present(
        "kind" to kind,
        "codec" to codec,
        "rate" to rate,
        "channels" to channels,
        "ms" to ms,
        "megabytes" to megabytes,
        "minutes" to minutes,
        "openMs" to openMs,
    )

    companion object {
        /** Two digits: an exact size or length could tell which book it is. */
        fun rounded(value: Double): Int {
            var unit = 1.0
            while (value / unit >= 100) unit *= 10
            return (Math.round(value / unit) * unit).toInt()
        }
    }
}

/** How long the steps of a request took, in milliseconds. */
data class StepTimes(val wait: Int? = null, val cut: Int? = null, val recognise: Int? = null) {
    fun wire(): Map<String, Any> = present("wait" to wait, "cut" to cut, "recognise" to recognise)
}

/** The class of the system that recognises, for the list of last attempts. */
const val SYSTEM_NAME = "SpeechRecognizer"

/** The answer of `recognise`, see `channel_speech_window_recogniser.dart`. */
fun wireOf(outcome: WindowOutcome, audio: AudioFacts?, times: StepTimes): Map<String, Any> {
    val answer: Map<String, Any> = when (outcome) {
        WindowOutcome.Cancelled -> mapOf("cancelled" to true)
        is WindowOutcome.Failure -> mapOf("failure" to outcome.reason.wire, "cause" to outcome.cause, "system" to SYSTEM_NAME)
        is WindowOutcome.Words -> mapOf("words" to outcome.words.map { mapOf("text" to it) }, "system" to SYSTEM_NAME)
    }
    return answer + present("audio" to audio?.wire(), "times" to times.wire())
}

private fun present(vararg pairs: Pair<String, Any?>): Map<String, Any> =
    pairs.mapNotNull { (key, value) -> value?.let { key to it } }.toMap()
