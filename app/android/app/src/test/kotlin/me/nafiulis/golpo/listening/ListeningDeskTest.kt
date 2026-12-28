package me.nafiulis.golpo.listening

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ListeningDeskTest {
    private val facts = FakeFacts()
    private val marks = FakeMarks()
    private val later = FakeLater()
    private val engines = ArrayList<FakeEngine>()
    private var languages: SpeechLanguages? = SpeechLanguages(installed = listOf("en-US"))
    private var asked = 0
    private var listenerSays: Boolean? = true
    private val desk = ListeningDesk(facts, marks, { FakeEngine(languages).also(engines::add) }, later) { done ->
        asked++
        facts.allowed = listenerSays == true
        done(listenerSays)
    }

    private fun support(language: String = "en"): SpeechSupport? {
        var answer: SpeechSupport? = null
        desk.support(language) { answer = it }
        return answer
    }

    private fun prepare(mayAsk: Boolean = false): Pair<SpeechSupport, String?>? {
        var answer: Pair<SpeechSupport, String?>? = null
        desk.prepare("en", mayAsk) { support, cause -> answer = support to cause }
        return answer
    }

    @Test
    fun `before Android 13 nothing is offered and no recogniser is made`() {
        facts.sdk = 32
        assertFalse(desk.isOffered)
        assertEquals(SpeechSupport.DEVICE_UNSUPPORTED, support())
        assertEquals(SpeechSupport.DEVICE_UNSUPPORTED, prepare(mayAsk = true)?.first)
        assertEquals(0, asked)
        assertTrue(engines.isEmpty())
    }

    @Test
    fun `without an on-device recogniser nobody is asked for the microphone`() {
        facts.recogniser = false
        facts.allowed = false
        assertTrue(desk.isOffered)
        assertEquals(SpeechSupport.DEVICE_UNSUPPORTED, support())
        assertEquals(SpeechSupport.DEVICE_UNSUPPORTED, prepare(mayAsk = true)?.first)
        assertEquals(0, asked)
        assertTrue(engines.isEmpty())
    }

    @Test
    fun `support never asks, and prepare only when it may`() {
        facts.allowed = false
        assertEquals(SpeechSupport.NEEDS_PERMISSION, support())
        assertEquals(SpeechSupport.NEEDS_PERMISSION, prepare()?.first)
        assertEquals(0, asked)
        assertTrue(engines.isEmpty())
        assertEquals(SpeechSupport.READY, prepare(mayAsk = true)?.first)
        assertEquals(1, asked)
    }

    @Test
    fun `a refused permission stays refused and is not asked for again`() {
        facts.allowed = false
        listenerSays = false
        assertEquals(SpeechSupport.PERMISSION_REFUSED, prepare(mayAsk = true)?.first)
        assertEquals(SpeechSupport.PERMISSION_REFUSED, support())
        assertEquals(SpeechSupport.PERMISSION_REFUSED, prepare(mayAsk = true)?.first)
        assertEquals(1, asked)
        assertTrue(engines.isEmpty())
        // The listener allows it in the system settings, and takes it back later.
        facts.allowed = true
        assertEquals(SpeechSupport.READY, support())
        facts.allowed = false
        assertEquals(SpeechSupport.NEEDS_PERMISSION, support())
    }

    @Test
    fun `a question closed without an answer is no refusal`() {
        facts.allowed = false
        listenerSays = null
        assertEquals(SpeechSupport.NEEDS_PERMISSION, prepare(mayAsk = true)?.first)
        assertFalse(marks.refused)
    }

    @Test
    fun `the yes to the microphone loads no language data`() {
        facts.allowed = false
        languages = SpeechLanguages(loadable = listOf("en-US"))
        assertEquals(SpeechSupport.NEEDS_DOWNLOAD, prepare(mayAsk = true)?.first)
        assertTrue(engines.all { it.loaded == null })
    }

    @Test
    fun `a missing language is loaded only by prepare`() {
        languages = SpeechLanguages(loadable = listOf("de-DE", "en-GB", "en-US"))
        assertEquals(SpeechSupport.NEEDS_DOWNLOAD, support())
        assertTrue(engines.all { it.loaded == null })
        assertNull(prepare())
        val loading = engines.last()
        assertEquals("en-US", loading.loaded)
        languages = SpeechLanguages(installed = listOf("en-US"))
        var answer: SpeechSupport? = null
        desk.support("en") { answer = it }
        assertEquals(SpeechSupport.READY, answer)
        loading.loadAnswer!!(null)
        assertTrue(engines.all { it.ended == 1 })
        assertTrue(later.isIdle)
    }

    @Test
    fun `a failed or endless download has a cause that can be logged`() {
        languages = SpeechLanguages(loadable = listOf("en-US"))
        var answer: Pair<SpeechSupport, String?>? = null
        desk.prepare("en", false) { support, cause -> answer = support to cause }
        engines.last().loadAnswer!!("SpeechRecognizer 5")
        assertEquals(SpeechSupport.NEEDS_DOWNLOAD to "download SpeechRecognizer 5", answer)
        desk.prepare("en", false) { support, cause -> answer = support to cause }
        later.pass(180_000)
        assertEquals(SpeechSupport.NEEDS_DOWNLOAD to "download too-slow", answer)
        assertTrue(engines.all { it.ended == 1 })
    }

    @Test
    fun `a marked device answers so before anything else`() {
        marks.risk = "pipe-not-read"
        facts.allowed = false
        assertEquals(SpeechSupport.MICROPHONE_RISK, support())
        assertEquals(SpeechSupport.MICROPHONE_RISK, prepare(mayAsk = true)?.first)
        assertEquals(0, asked)
        assertTrue(engines.isEmpty())
    }

    @Test
    fun `a recogniser that does not answer is given up`() {
        languages = null
        var answer: SpeechSupport? = null
        desk.support("en") { answer = it }
        later.pass(5_000)
        assertEquals(SpeechSupport.READY, answer)
        assertEquals(1, engines.single().ended)
    }

    @Test
    fun `languages`() {
        fun choice(wanted: String, vararg installed: String) = chooseLanguage(wanted, SpeechLanguages(installed.toList(), loadable = listOf("nl-NL")))
        assertEquals(LanguageChoice(SpeechSupport.READY, "en-GB"), choice("en-GB", "en-US", "en-GB"))
        assertEquals(LanguageChoice(SpeechSupport.READY, "en-US"), choice("en", "en-GB", "en-US"))
        assertEquals(LanguageChoice(SpeechSupport.READY, "en-GB"), choice("en", "en-GB"))
        assertEquals(LanguageChoice(SpeechSupport.NEEDS_DOWNLOAD, "nl-NL"), choice("nl", "en-US"))
        assertEquals(LanguageChoice(SpeechSupport.LANGUAGE_UNSUPPORTED, "la-LA"), choice("la", "en-US"))
        for ((error, support) in mapOf(9 to SpeechSupport.NEEDS_PERMISSION, 12 to SpeechSupport.LANGUAGE_UNSUPPORTED, 13 to SpeechSupport.NEEDS_DOWNLOAD, 14 to SpeechSupport.READY)) {
            assertEquals(support, chooseLanguage("en", SpeechLanguages(error = error)).support)
        }
    }
}
