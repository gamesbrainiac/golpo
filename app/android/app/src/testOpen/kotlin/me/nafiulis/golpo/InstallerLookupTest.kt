package me.nafiulis.golpo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The installer lookup picks the right call per API level and never guesses. */
class InstallerLookupTest {
    private fun lookup(sdk: Int, new: (String) -> String? = { "new:$it" }, old: (String) -> String? = { "old:$it" }) =
        InstallerLookup(sdk, new, old)

    @Test
    fun `API 30 and later use install source info`() {
        assertEquals("new:a.b", lookup(30).installerOf("a.b"))
        assertEquals("new:a.b", lookup(34).installerOf("a.b"))
    }

    @Test
    fun `older versions use the legacy installer name`() {
        assertEquals("old:a.b", lookup(29).installerOf("a.b"))
        assertEquals("old:a.b", lookup(21).installerOf("a.b"))
    }

    @Test
    fun `null and blank answers are not revealed`() {
        assertNull(lookup(33, new = { null }).installerOf("a.b"))
        assertNull(lookup(33, new = { "  " }).installerOf("a.b"))
        assertNull(lookup(26, old = { null }).installerOf("a.b"))
    }

    @Test
    fun `exceptions are not revealed`() {
        assertNull(lookup(33, new = { throw IllegalArgumentException("gone") }).installerOf("a.b"))
        assertNull(lookup(26, old = { throw SecurityException("no") }).installerOf("a.b"))
    }

    @Test
    fun `an over-long name is not trusted`() {
        assertNull(lookup(33, new = { "a".repeat(256) }).installerOf("a.b"))
    }

    @Test
    fun `the name is trimmed`() {
        assertEquals("com.android.vending", lookup(33, new = { " com.android.vending " }).installerOf("a.b"))
    }
}
