package me.nafiulis.golpo.listening

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WindowListenerTest {
    private val facts = FakeFacts()
    private val marks = FakeMarks()
    private val later = FakeLater()
    private val engines = ArrayList<FakeEngine>()
    private val cuts = ArrayList<(CutSound) -> Unit>()
    private val desk = ListeningDesk(facts, marks, { FakeEngine().also(engines::add) }, later) { it(null) }
    private val recordings = FakeRecordings()
    private val listener = WindowListener(desk, { _, _, done -> cuts += done }, later) { language, sound, done ->
        WindowRun(language, sound, { FakeEngine().also(engines::add) }, { FakePipe(isRead = true) }, recordings, marks, later, { it.run() }, done = done)
    }
    private val answers = LinkedHashMap<Int, WindowOutcome>()

    private fun ask(id: Int) = listener.recognise(SpeechWindow(id, "/book.m4b", 0, 15_000, "en")) {
        assertNull("answered once", answers.put(id, it.outcome))
    }

    private val sound = CutSound(ByteArray(SoundFeed.STEP), null, AudioFacts(kind = "mp4"))

    @Test
    fun `a new request waits until the one before has ended`() {
        ask(1)
        ask(2)
        assertEquals("the first is still cutting", 1, cuts.size)
        cuts[0](sound)
        assertEquals(WindowOutcome.Cancelled, answers[1])
        assertTrue("nothing was recognised for it", engines.isEmpty())
        assertEquals(2, cuts.size)
        cuts[1](sound)
        engines.single().listener!!.heard("word")
        engines.single().listener!!.ended()
        assertTrue(answers[2] is WindowOutcome.Words)
    }

    @Test
    fun `only the newest waits`() {
        ask(1)
        ask(2)
        ask(3)
        assertEquals(WindowOutcome.Cancelled, answers[2])
        cuts[0](sound)
        assertEquals(setOf(2, 1), answers.keys)
        assertEquals(2, cuts.size)
    }

    @Test
    fun `leaving the app ends the recogniser and what waits`() {
        ask(1)
        cuts[0](sound)
        listener.cancelAll()
        assertEquals(WindowOutcome.Cancelled, answers[1])
        assertEquals(1, engines.single().ended)
        listener.cancel(1)
        assertEquals(1, answers.size)
    }

    @Test
    fun `what the device cannot do is not even cut`() {
        val cases = mapOf<() -> Unit, String>(
            { facts.sdk = 32 } to "support-deviceUnsupported",
            { facts.sdk = 36; facts.recogniser = false } to "support-deviceUnsupported",
            { facts.recogniser = true; facts.allowed = false } to "support-needsPermission",
            { marks.refused = true } to "support-permissionRefused",
            { marks.risk = "x" } to "support-microphoneRisk",
        )
        for ((i, case) in cases.entries.withIndex()) {
            case.key()
            ask(i)
            assertEquals(WindowOutcome.Failure(WindowFailure.NOT_READY, case.value), answers[i])
        }
        assertTrue(cuts.isEmpty())
        assertTrue(engines.isEmpty())
    }

    @Test
    fun `the reason of the cut is passed on`() {
        ask(1)
        val failure = WindowOutcome.Failure(WindowFailure.AUDIO_NOT_ON_DEVICE, "no-file")
        cuts[0](CutSound(null, failure, null))
        assertEquals(failure, answers[1])
    }

    @Test
    fun `requests and answers on the channel`() {
        val good = mapOf("id" to 1, "location" to "/a", "startMs" to 5_000, "endMs" to 20_000L, "language" to "en")
        assertNotNull(SpeechWindow.of(good))
        assertNull(SpeechWindow.of(good - "location"))
        assertNull(SpeechWindow.of(good + ("endMs" to 5_000)))
        assertNull(SpeechWindow.of(good + ("endMs" to 5_000_000)))
        assertEquals(
            mapOf("words" to listOf(mapOf("text" to "word")), "system" to "SpeechRecognizer", "audio" to mapOf("kind" to "mp3"), "times" to mapOf("cut" to 3)),
            wireOf(WindowOutcome.Words(listOf("word")), AudioFacts(kind = "mp3"), StepTimes(cut = 3)),
        )
        assertEquals(620, AudioFacts.rounded(618.7))
        assertEquals(47, AudioFacts.rounded(47.2))
    }
}
