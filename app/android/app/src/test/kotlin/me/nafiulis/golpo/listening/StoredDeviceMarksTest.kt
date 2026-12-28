package me.nafiulis.golpo.listening

import android.content.SharedPreferences
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The marks are read from the store each time, so they outlive the app's process. */
class StoredDeviceMarksTest {
    private val file = HashMap<String, Any?>()

    private val editor: SharedPreferences.Editor = proxy { self, name, args ->
        if (name.startsWith("put")) file[args[0] as String] = args[1]
        if (name == "apply") null else self
    }
    private val stored: SharedPreferences = proxy { _, name, args ->
        if (name == "edit") editor else file[args[0] as String] ?: args[1]
    }

    private inline fun <reified T> proxy(crossinline answer: (Any, String, Array<Any?>) -> Any?): T =
        Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { self, method, args ->
            answer(self, method.name, args ?: emptyArray())
        } as T

    @Test
    fun `the misses of one process count in the next`() {
        repeat(WindowRun.MISSES) { process ->
            val marks = StoredDeviceMarks(stored)
            assertEquals(process, marks.unread)
            assertNull(marks.risk)
            val later = FakeLater()
            WindowRun("en", ByteArray(0), { FakeEngine() }, { FakePipe() }, FakeRecordings(), marks, later, {}) {}.begin()
            later.pass(WindowRun.READ_LIMIT_MS)
        }
        assertEquals("pipe-not-read", StoredDeviceMarks(stored).risk)
        assertEquals("a count of its own", 0, StoredDeviceMarks(stored).disturbed)
    }
}
