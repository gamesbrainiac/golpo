package me.nafiulis.golpo.listening

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What Golpo's own Android code must never do (locate-by-listening design D6). */
class ListeningSourcesTest {
    private val main = File("src/main/kotlin/me/nafiulis/golpo")
    private val sources = main.walk().filter { it.extension == "kt" }.associate { it.relativeTo(main).path to it.readText() }
    private val listening = sources.filterKeys { it.startsWith("listening/") }

    @Test
    fun `only the recogniser on the device is ever made`() {
        assertTrue(sources.size > 10)
        for ((name, text) in sources) assertFalse(name, Regex("""\bcreateSpeechRecognizer\s*\(""").containsMatchIn(text))
        assertEquals(listOf("listening/AndroidSpeech.kt"), sources.filterValues { "createOnDeviceSpeechRecognizer(" in it }.keys.toList())
    }

    @Test
    fun `no recorder, no file, no network and no log`() {
        val never = listOf("AudioRecord(", "MediaRecorder", "AudioRecord.", "Log.", "println", "FileOutputStream", "writeBytes", "writeText", "Socket", "URL", "HttpU", ".message", "printStackTrace")
        for ((name, text) in listening) for (word in never) assertFalse("$word in $name", word in text)
    }

    @Test
    fun `the microphone question is in one place`() {
        val asking = sources.filterValues { text -> text.lines().any { "requestPermissions(" in it && "RECORD_AUDIO" in it } }
        assertEquals(listOf("listening/ListeningChannel.kt"), asking.keys.toList())
        assertEquals(1, Regex("""\baskToRecord \{""").findAll(listening.values.joinToString()).count())
    }
}
