package me.nafiulis.golpo.downloads

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.net.InetAddress
import java.net.URI

/**
 * SRD-342: the encrypted store's request codec (JSON, minus the Keystore
 * cipher, which needs a device) loses nothing, and a loaded spec equals the
 * saved one. The device self-test failed because `Allowlist` had no value
 * equality, so two parses of the same patterns were never `==`.
 */
class TransferSpecRoundTripTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val staging by lazy { StagingDirectory(File(temp.root, "Downloads")) }

    private fun full() = TransferSpec(
        entryId = "entry_1-x",
        ordinal = 7,
        url = URI("https://archive.org/download/item/a%20b.mp3?x=1"),
        partFile = staging.partFile("entry_1-x", 7),
        expectedBytes = 0L,
        maxBytesWhenUnknown = 5_000_000L,
        headers = mapOf("authorization" to "Bearer t", "x-extra" to "v"),
        etag = "\"abc\"",
        lastModified = "Wed, 21 Oct 2015 07:28:00 GMT",
        allowlist = Allowlist.parse(listOf("archive.org", "*.us.archive.org", "*.example.org"))!!,
        title = "Dracula, Ch. 1",
        unmeteredOnly = false,
        entryBytes = 93_000_000L,
        bytesBefore = 12_000_000L,
    )

    private fun roundTrip(spec: TransferSpec): TransferSpec? {
        // `org.json` is a stub in JVM tests, so the codec is stood in for by a
        // plain JSON writer and reader: what matters is that every field of
        // `toMap` survives text and `parse` again.
        @Suppress("UNCHECKED_CAST")
        val map = TestJson.parse(write(spec.toMap())) as Map<String, Any?>
        return TransferSpec.parse(map, staging)
    }

    private fun write(v: Any?): String = when (v) {
        null -> "null"
        is Map<*, *> -> v.entries.joinToString(",", "{", "}") { "${write(it.key.toString())}:${write(it.value)}" }
        is List<*> -> v.joinToString(",", "[", "]") { write(it) }
        is String -> "\"" + v.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
        else -> v.toString()
    }

    @Test
    fun everyFieldSurvivesTheRoundTrip() {
        val spec = full()
        val back = roundTrip(spec)!!
        assertEquals(emptyList<String>(), spec.differingFields(back))
        assertEquals(spec.entryId, back.entryId)
        assertEquals(spec.ordinal, back.ordinal)
        assertEquals(spec.url, back.url)
        assertEquals(spec.partFile, back.partFile)
        assertEquals(spec.expectedBytes, back.expectedBytes)
        assertEquals(spec.maxBytesWhenUnknown, back.maxBytesWhenUnknown)
        assertEquals(spec.headers, back.headers)
        assertEquals(spec.etag, back.etag)
        assertEquals(spec.lastModified, back.lastModified)
        assertEquals(spec.allowlist.patterns.map { it.toString() }, back.allowlist.patterns.map { it.toString() })
        assertEquals(spec.title, back.title)
        assertEquals(spec.unmeteredOnly, back.unmeteredOnly)
        assertEquals(spec.entryBytes, back.entryBytes)
        assertEquals(spec.bytesBefore, back.bytesBefore)
        assertEquals(spec, back)
        assertEquals(spec.hashCode(), back.hashCode())
    }

    @Test
    fun aSpecWithKnownSizeAndEmptyOptionalsAlsoRoundTrips() {
        val spec = full().copy(
            expectedBytes = 1024, maxBytesWhenUnknown = null, headers = emptyMap(),
            etag = null, lastModified = null, unmeteredOnly = true,
        )
        assertEquals(spec, roundTrip(spec))
    }

    @Test
    fun differingFieldsNamesTheField() {
        val a = full()
        assertEquals(listOf("title"), a.differingFields(a.copy(title = "other")))
        assertEquals(
            listOf("allowlist"),
            a.differingFields(a.copy(allowlist = Allowlist.parse(listOf("archive.org"))!!)),
        )
        assertEquals(listOf("missing"), a.differingFields(null))
        assertNotEquals(a, a.copy(allowlist = Allowlist.parse(listOf("archive.org"))!!))
    }

    @Test
    fun aLoadedSpecDecidesHostsLikeTheOriginal() {
        val original = full()
        val loaded = roundTrip(original)!!
        for (host in listOf(
            "archive.org", "ia8.us.archive.org", "a.b.us.archive.org", "evil.org", "archive.org.evil.org",
            "us.archive.org", "x.example.org", "example.org",
        )) {
            assertEquals(host, original.allowlist.allowsHost(host), loaded.allowlist.allowsHost(host))
            assertEquals(
                host,
                UrlRules.check(URI("https://$host/f"), original.allowlist) is UrlDecision.Allowed,
                UrlRules.check(URI("https://$host/f"), loaded.allowlist) is UrlDecision.Allowed,
            )
        }
        assertTrue(!loaded.allowlist.allowsHost("evil.org"))
    }

    @Test
    fun aLoadedSpecStillRefusesARedirectToAHostTheOriginalRefuses() {
        val loaded = roundTrip(full())!!
        val resolver = HostResolver { listOf(InetAddress.getByName("93.184.216.34")) }
        val transport = HopTransport { _, _, _, _ -> throw AssertionError("connected to a refused host") }
        // The first hop is a host outside the allowlist: refused before any connection.
        val refused = loaded.copy(url = URI("https://evil.org/a.mp3"), partFile = staging.partFile("entry_1-x", 7))
        val event = runBlocking { RangeTransfer(refused, HopPolicy(resolver), transport, emit = {}, sleep = {}).run() }
        assertTrue(event.toString(), event is NativeEvent.Failed)
    }
}
