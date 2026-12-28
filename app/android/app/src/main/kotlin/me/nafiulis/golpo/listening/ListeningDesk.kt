package me.nafiulis.golpo.listening

import java.util.Locale

/** A language of the recogniser and what can be done with it. */
data class LanguageChoice(val support: SpeechSupport, val tag: String)

/**
 * The recogniser's language for [wanted] (BCP 47): the same region, else the usual one, else any region that is
 * installed; only then one that can be loaded.
 */
fun chooseLanguage(wanted: String, languages: SpeechLanguages): LanguageChoice {
    val usual = usualTag(wanted)
    when (languages.error) {
        null -> Unit
        ERROR_INSUFFICIENT_PERMISSIONS -> return LanguageChoice(SpeechSupport.NEEDS_PERMISSION, usual)
        ERROR_LANGUAGE_NOT_SUPPORTED -> return LanguageChoice(SpeechSupport.LANGUAGE_UNSUPPORTED, usual)
        ERROR_LANGUAGE_UNAVAILABLE -> return LanguageChoice(SpeechSupport.NEEDS_DOWNLOAD, usual)
        // It cannot say: the recognition itself will, with an error of its own.
        else -> return LanguageChoice(SpeechSupport.READY, usual)
    }
    fun of(tags: List<String>): String? =
        tags.firstOrNull { it.equals(wanted, ignoreCase = true) }
            ?: tags.firstOrNull { it.equals(usual, ignoreCase = true) }
            ?: tags.firstOrNull { languageOf(it) == languageOf(wanted) }
    of(languages.installed)?.let { return LanguageChoice(SpeechSupport.READY, it) }
    of(languages.pending + languages.loadable)?.let { return LanguageChoice(SpeechSupport.NEEDS_DOWNLOAD, it) }
    return LanguageChoice(SpeechSupport.LANGUAGE_UNSUPPORTED, usual)
}

private const val ERROR_INSUFFICIENT_PERMISSIONS = 9
private const val ERROR_LANGUAGE_NOT_SUPPORTED = 12
private const val ERROR_LANGUAGE_UNAVAILABLE = 13

private fun languageOf(tag: String) = Locale.forLanguageTag(tag.replace('_', '-')).language

/** `en` is `en-US`: a recogniser wants a region. */
private fun usualTag(tag: String): String = when {
    tag.contains('-') -> tag
    tag == "en" -> "en-US"
    else -> USUAL_REGION[tag]?.let { "$tag-$it" } ?: "$tag-${tag.uppercase(Locale.ROOT)}"
}

private val USUAL_REGION = mapOf("bn" to "BD", "cs" to "CZ", "da" to "DK", "el" to "GR", "hi" to "IN", "ja" to "JP", "ko" to "KR", "pt" to "BR", "sv" to "SE", "uk" to "UA", "zh" to "CN")

/**
 * What may be asked of this device, in which order, and the ONLY place that lets Android ask its microphone
 * question (design D6). The question comes from [prepare] alone, and only when Dart says that Golpo's own
 * explanation was just answered with yes; one call asks for the permission OR loads language data, never both.
 */
class ListeningDesk(
    private val facts: DeviceFacts,
    private val marks: DeviceMarks,
    private val engines: () -> SpeechEngine,
    private val later: Later,
    /** Shows Android's question; the answer is null when it was closed without one. */
    private val askToRecord: ((Boolean?) -> Unit) -> Unit,
) {
    /** Whether Settings has a switch at all: Android 13 and later. */
    val isOffered get() = facts.sdk >= FIRST_SDK

    /** What stands in the way before any language is looked at, or null. Starts no recogniser. */
    fun block(): SpeechSupport? = when {
        !isOffered -> SpeechSupport.DEVICE_UNSUPPORTED
        marks.risk != null -> SpeechSupport.MICROPHONE_RISK
        !facts.hasOnDeviceRecogniser() -> SpeechSupport.DEVICE_UNSUPPORTED
        facts.mayRecord() -> {
            // Allowed in the system settings after a no.
            if (marks.refused) marks.refused = false
            null
        }
        marks.refused -> SpeechSupport.PERMISSION_REFUSED
        else -> SpeechSupport.NEEDS_PERMISSION
    }

    /** Asks nobody anything and loads nothing. */
    fun support(language: String, done: (SpeechSupport) -> Unit) = choose(language) { done(it.support) }

    fun prepare(language: String, mayAskToRecord: Boolean, done: (SpeechSupport, cause: String?) -> Unit) {
        when (val block = block()) {
            null -> choose(language) { choice ->
                if (choice.support == SpeechSupport.NEEDS_DOWNLOAD) {
                    load(language, choice.tag, done)
                } else {
                    done(choice.support, null)
                }
            }
            SpeechSupport.NEEDS_PERMISSION ->
                if (!mayAskToRecord) {
                    done(block, null)
                } else {
                    askToRecord { allowed ->
                        if (allowed == false) marks.refused = true
                        support(language) { done(it, null) }
                    }
                }
            else -> done(block, null)
        }
    }

    private fun choose(language: String, done: (LanguageChoice) -> Unit) {
        block()?.let { return done(LanguageChoice(it, language)) }
        once(LANGUAGES_LIMIT_MS, SpeechLanguages(error = 0), { engine, answer -> engine.languages(language, answer) }) {
            done(chooseLanguage(language, it))
        }
    }

    private fun load(language: String, tag: String, done: (SpeechSupport, String?) -> Unit) {
        once<String?>(LOAD_LIMIT_MS, "too-slow", { engine, answer -> engine.load(tag, answer) }) { cause ->
            support(language) { done(it, cause?.let { c -> "download $c" }) }
        }
    }

    /** One question to a recogniser of its own, which is ended after the first answer or the limit. */
    private fun <T> once(limitMs: Long, late: T, ask: (SpeechEngine, (T) -> Unit) -> Unit, done: (T) -> Unit) {
        val engine = engines()
        var open = true
        var forget: () -> Unit = {}
        val answer = { value: T ->
            if (open) {
                open = false
                forget()
                engine.end()
                done(value)
            }
        }
        forget = later.after(limitMs) { answer(late) }
        ask(engine, answer)
    }

    companion object {
        /** Android 13: the first with `EXTRA_AUDIO_SOURCE`. */
        const val FIRST_SDK = 33
        private const val LANGUAGES_LIMIT_MS = 5_000L
        private const val LOAD_LIMIT_MS = 180_000L
    }
}
