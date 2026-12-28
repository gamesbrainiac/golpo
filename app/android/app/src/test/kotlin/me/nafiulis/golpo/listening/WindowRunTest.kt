package me.nafiulis.golpo.listening

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WindowRunTest {
    private val later = FakeLater()
    private val marks = FakeMarks()
    private val recordings = FakeRecordings()
    private val engines = ArrayList<FakeEngine>()
    private val pipes = ArrayList<FakePipe>()
    private val feeds = ArrayList<Runnable>()
    private val outcomes = ArrayList<WindowOutcome>()
    private var languages: SpeechLanguages? = SpeechLanguages(installed = listOf("en-US"))
    private var isRead = true
    private val sound = ByteArray(SoundFeed.STEP * 3) { 7 }

    private val run = WindowRun(
        "en",
        sound,
        { FakeEngine(languages).also(engines::add) },
        { FakePipe(isRead = isRead).also(pipes::add) },
        recordings,
        marks,
        later,
        { feeds += it },
        done = { outcomes += it },
    )

    /** Starts it; with a reader the whole sound goes through. */
    private fun begin() {
        run.begin()
        if (isRead) feeds.last().run()
    }

    private fun assertAllClosed() {
        assertTrue(engines.all { it.ended > 0 })
        assertTrue(pipes.all { it.closed })
        assertFalse(recordings.isWatched)
        assertTrue(later.isIdle)
        assertEquals(1, outcomes.size)
    }

    @Test
    fun `the words come back and nothing is marked`() {
        begin()
        assertEquals("en-US", engines.single().started)
        engines.single().listener!!.heard("once upon")
        engines.single().listener!!.heard(" a  time ")
        later.pass(5_300)
        engines.single().listener!!.ended()
        assertEquals(listOf("once", "upon", "a", "time"), (outcomes.single() as WindowOutcome.Words).words)
        assertNull(marks.risk)
        assertAllClosed()
    }

    @Test
    fun `an unread pipe stops it after half a second and marks the device`() {
        isRead = false
        begin()
        later.pass(499)
        assertTrue(outcomes.isEmpty())
        later.pass(1)
        assertEquals(WindowOutcome.Failure(WindowFailure.NOT_READY, "pipe-not-read"), outcomes.single())
        assertEquals("pipe-not-read", marks.risk)
        assertAllClosed()
    }

    @Test
    fun `words that nobody can have read mark the device at once`() {
        isRead = false
        begin()
        engines.single().listener!!.heard("somebody in the room")
        assertEquals("words-without-reading", marks.risk)
        assertFalse(outcomes.single().toString().contains("room"))
        assertAllClosed()
    }

    @Test
    fun `a recording that ends with the recogniser was the recogniser's`() {
        begin()
        recordings.become(41)
        assertEquals("stopped at once", 1, engines.single().ended)
        assertTrue(pipes.single().closed)
        assertTrue("not judged yet", outcomes.isEmpty())
        later.pass(200)
        recordings.become()
        assertEquals("microphone-opened", marks.risk)
        assertEquals(WindowOutcome.Failure(WindowFailure.NOT_READY, "microphone-opened"), outcomes.single())
        assertAllClosed()
    }

    @Test
    fun `a recording that goes on is another app's and marks nothing`() {
        begin()
        recordings.become(41)
        assertEquals(1, engines.single().ended)
        later.pass(1_000)
        assertEquals(WindowOutcome.Failure(WindowFailure.OTHER_RECORDING, "recording-of-another-app"), outcomes.single())
        assertNull(marks.risk)
        assertAllClosed()
    }

    @Test
    fun `the second time in a row marks the device`() {
        marks.disturbed = 1
        begin()
        recordings.become(41)
        later.pass(1_000)
        assertEquals("microphone-opened-twice", marks.risk)
        assertAllClosed()
    }

    @Test
    fun `an undisturbed recognition between ends the count`() {
        marks.disturbed = 1
        begin()
        engines.single().listener!!.heard("word")
        engines.single().listener!!.ended()
        assertEquals(0, marks.disturbed)
    }

    @Test
    fun `a recording from before does not count, also when it ends`() {
        recordings.now = setOf(5)
        begin()
        recordings.become(5)
        recordings.become()
        engines.single().listener!!.heard("word")
        engines.single().listener!!.ended()
        assertTrue(outcomes.single() is WindowOutcome.Words)
        assertNull(marks.risk)
    }

    @Test
    fun `a recording whose message is late is seen before the answer`() {
        begin()
        engines.single().listener!!.heard("word")
        recordings.now = setOf(41)
        engines.single().listener!!.ended()
        assertTrue(outcomes.isEmpty())
        recordings.become()
        assertEquals("microphone-opened", marks.risk)
    }

    @Test
    fun `an empty answer is tried once more at normal speed`() {
        begin()
        engines[0].listener!!.failed(7)
        assertTrue(outcomes.isEmpty())
        assertEquals("the first is ended before the second begins", 1, engines[0].ended)
        assertEquals(2, engines.size)
        feeds.last().run()
        engines[1].listener!!.ended()
        assertEquals(0, (outcomes.single() as WindowOutcome.Words).words.size)
        assertEquals(2, engines.size)
        assertAllClosed()
    }

    @Test
    fun `an error of the system has its number`() {
        begin()
        engines.single().listener!!.failed(11)
        assertEquals(WindowOutcome.Failure(WindowFailure.FAILED, "SpeechRecognizer 11"), outcomes.single())
        assertAllClosed()
    }

    @Test
    fun `a missing language starts nothing`() {
        languages = SpeechLanguages(loadable = listOf("en-US"))
        run.begin()
        assertEquals(WindowOutcome.Failure(WindowFailure.NOT_READY, "language-needsDownload"), outcomes.single())
        assertNull(engines.single().started)
        assertNull(engines.single().loaded)
        assertTrue(pipes.isEmpty())
        assertAllClosed()
    }

    @Test
    fun `a cancel stops the recogniser and closes the pipe at once`() {
        begin()
        val listener = engines.single().listener!!
        run.cancel()
        assertEquals(WindowOutcome.Cancelled, outcomes.single())
        listener.heard("late")
        listener.ended()
        recordings.become(41)
        assertNull(marks.risk)
        assertAllClosed()
    }

    @Test
    fun `a cancel while it is judged who recorded still marks the device`() {
        begin()
        recordings.become(41)
        run.cancel()
        assertTrue(outcomes.isEmpty())
        recordings.become()
        assertEquals("microphone-opened", marks.risk)
        assertEquals(WindowOutcome.Cancelled, outcomes.single())
        assertAllClosed()
    }

    // --------------------------------------------------------------- the feed

    @Test
    fun `reading is proven by more than the pipe holds, and only then comes the book`() {
        val pipe = FakePipe(isRead = true)
        val waits = ArrayList<Long>()
        val feed = SoundFeed(pipe, sound, SoundFeed.FAST_WAIT_MS) { waits += it }
        feed.run()
        assertTrue(feed.isRead)
        assertTrue(pipe.handedOver)
        assertTrue(pipe.writingClosed)
        assertArrayEquals(ByteArray(pipe.capacity + SoundFeed.STEP) + sound, pipe.written.toByteArray())
        assertEquals("one wait for each 100 ms of sound", listOf(33L, 33L, 33L), waits)
    }

    @Test
    fun `a full pipe is no reader, and nothing of the book went into it`() {
        val pipe = FakePipe()
        var feed: SoundFeed? = null
        var waits = 0
        feed = SoundFeed(pipe, sound, SoundFeed.FAST_WAIT_MS) { if (++waits == 100) feed!!.stop() }
        feed.run()
        assertFalse(feed.isRead)
        assertFalse(pipe.handedOver)
        assertEquals(pipe.capacity, pipe.written.size())
        assertTrue(pipe.written.toByteArray().all { it == 0.toByte() })
    }
}
