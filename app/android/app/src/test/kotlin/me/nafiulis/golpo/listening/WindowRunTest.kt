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

    private val reads = ArrayList<Long>()

    private val run = newRun()

    private fun newRun() = WindowRun(
        "en",
        sound,
        { FakeEngine(languages).also(engines::add) },
        { FakePipe(isRead = isRead).also(pipes::add) },
        recordings,
        marks,
        later,
        { feeds += it },
        { reads += it },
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

    private val notStarted = WindowOutcome.Failure(WindowFailure.NOT_STARTED, "pipe-not-read")

    /** One recognition of its own that nobody reads. */
    private fun miss() {
        isRead = false
        newRun().begin()
        later.pass(WindowRun.READ_LIMIT_MS)
    }

    /** One recognition of its own whose reader begins [after] so many ms. */
    private fun readAfter(after: Long) {
        isRead = false
        newRun().begin()
        later.pass(after)
        pipes.last().isRead = true
        feeds.last().run()
        engines.last().listener!!.heard("word")
        engines.last().listener!!.ended()
    }

    @Test
    fun `an unread pipe stops it after 3 seconds and marks nothing`() {
        isRead = false
        begin()
        later.pass(2_999)
        assertTrue(outcomes.isEmpty())
        later.pass(1)
        assertEquals(notStarted, outcomes.single())
        assertNull(marks.risk)
        assertEquals(1, marks.unread)
        assertTrue(reads.isEmpty())
        assertAllClosed()
    }

    @Test
    fun `a reader that begins after 600 ms, or just before the limit, is in time`() {
        for (after in listOf(600L, 2_999L)) {
            outcomes.clear()
            readAfter(after)
            assertEquals(listOf("word"), (outcomes.single() as WindowOutcome.Words).words)
            assertNull(marks.risk)
            assertEquals(0, marks.unread)
        }
    }

    @Test
    fun `the time until it read is told once`() {
        isRead = false
        begin()
        later.pass(600)
        pipes.single().isRead = true
        feeds.single().run()
        later.pass(5_000)
        assertEquals(listOf(620L), reads)
        assertTrue("the limit is over", outcomes.isEmpty())
    }

    @Test
    fun `three in a row mark the device`() {
        repeat(2) { miss() }
        assertNull(marks.risk)
        miss()
        assertEquals("pipe-not-read", marks.risk)
        assertEquals(
            listOf(notStarted, notStarted, WindowOutcome.Failure(WindowFailure.NOT_READY, "pipe-not-read")),
            outcomes,
        )
    }

    @Test
    fun `a recognition that read ends the count, whatever became of it`() {
        repeat(2) { miss() }
        readAfter(600)
        repeat(2) { miss() }
        assertNull(marks.risk)
        isRead = true
        newRun().begin()
        feeds.last().run()
        engines.last().listener!!.failed(11)
        assertEquals(0, marks.unread)
        marks.unread = 2
        val cancelled = newRun()
        cancelled.begin()
        feeds.last().run()
        cancelled.cancel()
        assertEquals("cancelled after it had read", 0, marks.unread)
    }

    @Test
    fun `a cancel or an error before the reading neither counts nor ends the count`() {
        marks.unread = 2
        isRead = false
        val cancelled = newRun()
        cancelled.begin()
        later.pass(2_000)
        cancelled.cancel()
        assertEquals(WindowOutcome.Cancelled, outcomes.last())
        assertEquals(2, marks.unread)
        newRun().begin()
        engines.last().listener!!.failed(8)
        assertEquals(WindowOutcome.Failure(WindowFailure.FAILED, "SpeechRecognizer 8"), outcomes.last())
        assertEquals(2, marks.unread)
        later.pass(10_000)
        assertNull(marks.risk)
    }

    @Test
    fun `an answer without words before anybody read is a miss`() {
        isRead = false
        for (end in listOf<(SpeechListener) -> Unit>({ it.failed(7) }, { it.failed(6) }, { it.ended() })) {
            marks.unread = 0
            engines.clear()
            newRun().begin()
            later.pass(1_500)
            end(engines.single().listener!!)
            assertEquals(notStarted, outcomes.last())
            assertEquals(1, marks.unread)
        }
    }

    @Test
    fun `the second try has the limit too and is one miss of its own`() {
        marks.unread = 2
        begin()
        isRead = false
        engines[0].listener!!.failed(7)
        assertEquals("the first try has read", 0, marks.unread)
        later.pass(2_999)
        assertTrue(outcomes.isEmpty())
        later.pass(1)
        assertEquals(notStarted, outcomes.single())
        assertEquals(1, marks.unread)
        assertNull(marks.risk)
        assertAllClosed()
    }

    @Test
    fun `a recording during the longer wait stops it at once`() {
        isRead = false
        begin()
        later.pass(2_000)
        recordings.become(41)
        assertEquals("stopped at once", 1, engines.single().ended)
        assertTrue(pipes.single().closed)
        later.pass(200)
        recordings.become()
        assertEquals("microphone-opened", marks.risk)
        assertEquals("not a miss", 0, marks.unread)
        assertAllClosed()
    }

    @Test
    fun `a recording whose message is late is seen at the limit`() {
        isRead = false
        begin()
        later.pass(2_500)
        recordings.now = setOf(41)
        later.pass(500)
        assertTrue("judged first", outcomes.isEmpty())
        recordings.become()
        assertEquals("microphone-opened", marks.risk)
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
