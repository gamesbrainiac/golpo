package me.nafiulis.golpo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Cast availability guard: one check, failures mean unavailable, nothing retried. */
class CastAvailabilityTest {
    @Test
    fun `asks once and remembers a yes`() {
        var asked = 0
        val guard = CastAvailability { asked++; true }
        assertNull(guard.answer)
        assertTrue(guard.isAvailable())
        assertTrue(guard.isAvailable())
        assertEquals(1, asked)
        assertEquals(1, guard.probeCount)
    }

    @Test
    fun `asks once and remembers a no`() {
        var asked = 0
        val guard = CastAvailability { asked++; false }
        repeat(5) { assertFalse(guard.isAvailable()) }
        assertEquals(1, asked)
    }

    @Test
    fun `an exception means unavailable and is not thrown`() {
        val guard = CastAvailability { throw IllegalStateException("no services") }
        assertFalse(guard.isAvailable())
        assertEquals(1, guard.probeCount)
    }

    @Test
    fun `a linkage error means unavailable and is not thrown`() {
        val guard = CastAvailability { throw NoClassDefFoundError("com/google/android/gms/Foo") }
        assertFalse(guard.isAvailable())
        assertFalse(guard.isAvailable())
        assertEquals(1, guard.probeCount)
    }

    @Test
    fun `a framework failure after a yes is remembered as unavailable`() {
        val guard = CastAvailability { true }
        assertTrue(guard.isAvailable())
        guard.markUnavailable()
        assertFalse(guard.isAvailable())
        assertEquals(1, guard.probeCount)
    }
}
