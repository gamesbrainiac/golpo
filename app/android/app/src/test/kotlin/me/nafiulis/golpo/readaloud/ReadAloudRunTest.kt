package me.nafiulis.golpo.readaloud

import java.io.File
import java.util.Locale
import me.nafiulis.golpo.listening.FakeLater
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class FakeVoiceEngine(private val offered: List<VoiceFacts>, private val takes: Boolean = true) : VoiceEngine {
    lateinit var opened: (ReadingEnd?) -> Unit
    var ended: ((ReadingEnd) -> Unit)? = null
    var voice: String? = null
    var pieces = emptyList<String>()
    var closed = 0

    override fun open(done: (ReadingEnd?) -> Unit) {
        opened = done
    }

    override fun voices() = offered
    override val chosen: String? = null
    override fun speak(voice: String, pieces: List<String>, done: (ReadingEnd) -> Unit): Boolean {
        this.voice = voice
        this.pieces = pieces
        ended = done
        return takes
    }

    override var isSpeaking = true
    override fun close() {
        closed++
    }
}

class ReadAloudRunTest {
    private val later = FakeLater()
    private val ends = ArrayList<ReadingEnd>()
    private val english = VoiceFacts("en-local", Locale.US)

    private fun run(engine: VoiceEngine, pieces: List<String> = listOf("One.", "Two.")) =
        ReadAloudRun(pieces, "en", Locale.UK, engine, later) { ends += it }.also { it.begin() }

    private fun assertOver(engine: FakeVoiceEngine, end: ReadingEnd) {
        assertEquals(listOf(end), ends)
        assertEquals(1, engine.closed)
        assertTrue(later.isIdle)
    }

    @Test
    fun `everything is read, however long it takes`() {
        val engine = FakeVoiceEngine(listOf(english))
        run(engine)
        engine.opened(null)
        assertEquals("en-local", engine.voice)
        assertEquals(listOf("One.", "Two."), engine.pieces)
        later.pass(600_000)
        assertTrue(ends.isEmpty())
        engine.ended!!(ReadingEnd.FINISHED)
        assertOver(engine, ReadingEnd.FINISHED)
    }

    @Test
    fun `a stop while the service connects, and its late answer`() {
        val engine = FakeVoiceEngine(listOf(english))
        val run = run(engine)
        run.stop()
        engine.opened(null)
        run.stop()
        assertNull(engine.voice)
        assertOver(engine, ReadingEnd.STOPPED)
    }

    @Test
    fun `a late word of the service after a stop`() {
        val engine = FakeVoiceEngine(listOf(english))
        val run = run(engine)
        engine.opened(null)
        run.stop()
        engine.ended!!(ReadingEnd.FINISHED)
        assertOver(engine, ReadingEnd.STOPPED)
    }

    @Test
    fun `no voice for the language`() {
        val engine = FakeVoiceEngine(listOf(VoiceFacts("de", Locale.GERMANY)))
        run(engine)
        engine.opened(null)
        assertNull(engine.voice)
        assertOver(engine, ReadingEnd.NO_VOICE)
    }

    @Test
    fun `no service, or one that never connects`() {
        val none = FakeVoiceEngine(emptyList())
        run(none)
        none.opened(ReadingEnd.NO_VOICE)
        assertOver(none, ReadingEnd.NO_VOICE)
        ends.clear()
        val mute = FakeVoiceEngine(listOf(english))
        run(mute)
        later.pass(ReadAloudRun.OPEN_LIMIT_MS)
        assertOver(mute, ReadingEnd.FAILED)
    }

    @Test
    fun `a service that refuses, or dies in the middle`() {
        val refusing = FakeVoiceEngine(listOf(english), takes = false)
        run(refusing)
        refusing.opened(null)
        assertOver(refusing, ReadingEnd.FAILED)
        ends.clear()
        val dying = FakeVoiceEngine(listOf(english))
        run(dying)
        dying.opened(null)
        later.pass(ReadAloudRun.WATCH_MS)
        dying.isSpeaking = false
        later.pass(ReadAloudRun.WATCH_MS)
        assertTrue("a short silence is none", ends.isEmpty())
        later.pass(ReadAloudRun.WATCH_MS)
        assertOver(dying, ReadingEnd.FAILED)
    }

    @Test
    fun `nothing to read`() {
        val engine = FakeVoiceEngine(listOf(english))
        run(engine, emptyList())
        assertOver(engine, ReadingEnd.FINISHED)
    }

    private fun choose(language: String, vararg voices: VoiceFacts, chosen: String? = null, device: Locale = Locale.UK) =
        chooseVoice(voices.toList(), language, chosen, device)?.name

    @Test
    fun `a voice that needs the network or is not there is never taken`() {
        val network = VoiceFacts("network", Locale.US, quality = 500, needsNetwork = true)
        val missing = VoiceFacts("missing", Locale.US, quality = 500, isInstalled = false)
        assertNull(choose("en", network, missing, chosen = "network"))
        assertEquals("en-local", choose("en", network, missing, english, chosen = "network"))
    }

    @Test
    fun `the voice of the user, then the country, then the best`() {
        val american = VoiceFacts("us", Locale.US, quality = 300)
        val better = VoiceFacts("us-better", Locale.US, quality = 400)
        val british = VoiceFacts("gb", Locale.UK, quality = 200)
        val all = arrayOf(american, better, british)
        assertEquals("us", choose("en", *all, chosen = "us"))
        assertEquals("gb", choose("en", *all))
        assertEquals("us-better", choose("en", *all, device = Locale.GERMANY))
        assertEquals("us-better", choose("en-US", *all, chosen = "gb"))
        assertEquals("us", choose("en-US", *all, chosen = "us"))
        assertEquals("us-better", choose("en-AU", *all))
    }

    @Test
    fun `three letter names of older services, and tags that say nothing`() {
        val old = VoiceFacts("old", Locale("eng", "GBR"))
        assertEquals("old", choose("en-GB", old, english))
        assertNull(choose("", english))
        assertNull(choose("und", english))
        assertNull(choose("not a tag", english))
    }

    @Test
    fun `no log, no file and no network`() {
        val never = listOf("Log.", "println", "printStackTrace", ".message", "synthesizeToFile", "File", "Socket", "Http", "URL")
        val sources = File("src/main/kotlin/me/nafiulis/golpo/readaloud").listFiles()!!
        assertEquals(2, sources.size)
        for (source in sources) for (word in never) assertFalse("$word in ${source.name}", word in source.readText())
    }
}
