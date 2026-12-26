package me.nafiulis.golpo.downloads

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Task 3.46: a foreground service is believed when the system says it is there, never because the call returned. */
class ForegroundHoldTest {
    private var up = false
    private var clock = 0L
    private var onSleep: () -> Unit = {}
    private val hold = ForegroundHold({ up }, { clock }) {
        clock += it
        onSleep()
    }

    @Test
    fun `a call that returns without a service is not a service`() = runBlocking {
        // WorkManager only logs the refusal of Service.startForeground.
        assertFalse(hold.ask {})
        assertFalse(hold.held)
        assertEquals(ForegroundHold.CONFIRM_MS, clock)
    }

    @Test
    fun `a service that comes up a moment later is one`() = runBlocking {
        onSleep = { if (clock >= 200) up = true }
        assertTrue(hold.ask {})
        assertTrue(hold.held)
        assertEquals(200L, clock)
    }

    @Test
    fun `a service lost later, or up late, is noticed once`() = runBlocking {
        up = true
        hold.ask {}
        assertEquals(ForegroundHold.Change.NONE, hold.look())
        up = false
        assertEquals(ForegroundHold.Change.LOST, hold.look())
        assertFalse(hold.held)
        assertEquals(ForegroundHold.Change.NONE, hold.look())
        up = true
        assertEquals(ForegroundHold.Change.GAINED, hold.look())
        assertTrue(hold.held)
    }

    @Test
    fun `a service this worker never asked for is not its own`() {
        up = true
        assertEquals(ForegroundHold.Change.NONE, hold.look())
        assertFalse(hold.held)
        assertFalse("a time limit is not about this worker", hold.asked)
    }

    @Test
    fun `a refused call is thrown on and counts as not asked`() = runBlocking {
        try {
            hold.ask { throw IllegalStateException("not allowed") }
            fail("thrown on")
        } catch (e: IllegalStateException) {
            // As promote() expects.
        }
        assertFalse(hold.held)
        assertFalse(hold.asked)
    }

    @Test
    fun `a stop inside the call counts as asked`() = runBlocking {
        try {
            hold.ask { throw CancellationException("the time limit") }
            fail("thrown on")
        } catch (e: CancellationException) {
            // The system stopped the work because of this call.
        }
        assertTrue(hold.asked)
    }

    @Test
    fun `after a refusal it asks once a minute, at once when the app is there`() = runBlocking {
        assertTrue(hold.mayAsk(appThere = false))
        hold.ask {}
        assertFalse(hold.mayAsk(appThere = false))
        assertTrue(hold.mayAsk(appThere = true))
        clock = ForegroundHold.ASK_AGAIN_MS
        assertTrue(hold.mayAsk(appThere = false))
    }
}
