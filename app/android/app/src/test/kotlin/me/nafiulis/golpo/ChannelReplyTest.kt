package me.nafiulis.golpo

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ChannelReplyTest {
    @Test
    fun `a handler that returns nothing answers null`() {
        val nothing: Any? = run { }
        assertTrue(nothing is Unit)
        assertNull(channelReply(nothing))
    }

    @Test
    fun `values the codec can encode pass through unchanged`() {
        assertNull(channelReply(null))
        assertEquals(true, channelReply(true))
        assertEquals("ok", channelReply("ok"))
        assertEquals(listOf(mapOf("id" to "a")), channelReply(listOf(mapOf("id" to "a"))))
    }

    /**
     * Every channel that computes an answer off the main thread and posts it
     * must pass it through [channelReply]: a bare `result.success(answer)`
     * crashed the app on a device when the handler returned Unit.
     */
    @Test
    fun `no channel posts a computed answer without channelReply`() {
        val root = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { File(it, "src/main/kotlin/me/nafiulis/golpo") }
            .firstOrNull { it.isDirectory }
            ?: File("app/src/main/kotlin/me/nafiulis/golpo")
        assertTrue("source root not found from ${File("").absolutePath}", root.isDirectory)
        val offenders = root.walkTopDown()
            .filter { it.isFile && it.extension == "kt" }
            .filter { file ->
                val lines = file.readLines()
                lines.withIndex().any { (i, line) ->
                    line.contains("result.success(answer)") &&
                        lines.subList(maxOf(0, i - 3), i + 1).none { it.contains("channelReply(") }
                }
            }
            .map { it.name }
            .toList()
        assertEquals(emptyList<String>(), offenders)
    }
}
