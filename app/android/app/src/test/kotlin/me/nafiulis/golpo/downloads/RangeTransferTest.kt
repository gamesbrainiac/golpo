package me.nafiulis.golpo.downloads

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.URI

/**
 * The native transfer loop with a fake resolver and a fake transport: the
 * redirect policy (allowlist on every hop, hop limit, loops), the address
 * refusal before any connection, the pinning of each hop to the vetted
 * addresses, headers that stay on their origin, resume with `If-Range`,
 * and the size limit.
 */
class RangeTransferTest {
    @get:Rule
    val temp = TemporaryFolder()

    private class Exchange(val host: String, val addresses: List<InetAddress>, val head: RequestHead)

    private class FakeNet(private val dns: Map<String, List<String>>) : HostResolver, HopTransport {
        val lookups = ArrayList<String>()
        val exchanges = ArrayList<Exchange>()
        val responses = ArrayDeque<String>()
        var bodies = ArrayDeque<ByteArray>()

        override fun lookup(host: String): List<InetAddress> {
            lookups.add(host)
            val answer = dns[host] ?: throw IOException("no such host")
            return answer.map { InetAddress.getByName(it) }
        }

        override fun exchange(
            host: String,
            addresses: List<InetAddress>,
            head: RequestHead,
            onOpen: (Closeable) -> Unit,
        ): HttpResponse {
            exchanges.add(Exchange(host, addresses, head))
            val headText = responses.removeFirstOrNull() ?: throw IOException("connection refused")
            val body = if (bodies.isEmpty()) ByteArray(0) else bodies.removeFirst()
            val raw = headText.replace("\n", "\r\n").toByteArray(Charsets.ISO_8859_1) + body
            return Http1.readResponse(ByteArrayInputStream(raw), Closeable {})
        }
    }

    private val public = "93.184.216.34"

    private fun spec(
        url: String = "https://librivox.org/a.mp3",
        size: Long = 10,
        headers: Map<String, String> = emptyMap(),
        etag: String? = null,
        allowlist: List<String> = listOf("librivox.org", "*.archive.org"),
    ): TransferSpec {
        val staging = StagingDirectory(File(temp.root, "Downloads"))
        return TransferSpec(
            entryId = "e1",
            ordinal = 0,
            url = URI(url),
            partFile = staging.partFile("e1", 0),
            expectedBytes = size,
            maxBytesWhenUnknown = null,
            headers = headers,
            etag = etag,
            lastModified = null,
            allowlist = Allowlist.parse(allowlist)!!,
            title = "Dracula",
            unmeteredOnly = true,
        )
    }

    private fun run(spec: TransferSpec, net: FakeNet, events: MutableList<NativeEvent> = ArrayList()): NativeEvent =
        runBlocking {
            RangeTransfer(spec, HopPolicy(net), net, emit = { events.add(it) }, sleep = {}).run()
        }

    private fun ok(body: String, extra: String = "") =
        "HTTP/1.1 200 OK\nContent-Length: ${body.length}\n$extra\n"

    @Test
    fun downloadsAndPinsTheConnectionToTheVettedAddress() {
        val net = FakeNet(mapOf("librivox.org" to listOf(public)))
        net.responses.add(ok("0123456789", "ETag: \"v1\"\n"))
        net.bodies.add("0123456789".toByteArray())
        val s = spec()
        val events = ArrayList<NativeEvent>()
        val last = run(s, net, events)
        assertEquals(NativeEvent.Completed(10), last)
        assertArrayEquals("0123456789".toByteArray(), s.partFile.readBytes())
        assertEquals(listOf("librivox.org"), net.lookups)
        assertEquals(listOf(InetAddress.getByName(public)), net.exchanges.single().addresses)
        assertEquals("librivox.org", net.exchanges.single().head.host)
        assertTrue(events.any { it is NativeEvent.Progress && it.etag == "\"v1\"" })
    }

    @Test
    fun privateAddressRefusedBeforeAnyConnection() {
        for (bad in listOf("10.0.0.1", "127.0.0.1", "169.254.169.254", "100.64.0.1", "::1", "fe80::1", "::ffff:192.168.1.1", "64:ff9b::a00:1", "224.0.0.1", "0.0.0.0")) {
            val net = FakeNet(mapOf("librivox.org" to listOf(public, bad)))
            val last = run(spec(), net)
            assertTrue("$bad: $last", last is NativeEvent.Failed && last.kind == FailureKind.unsafeLink)
            assertTrue("$bad: no connection", net.exchanges.isEmpty())
        }
    }

    @Test
    fun redirectOffTheAllowlistIsNotFollowed() {
        val net = FakeNet(mapOf("librivox.org" to listOf(public), "evil.com" to listOf(public)))
        net.responses.add("HTTP/1.1 302 Found\nLocation: https://evil.com/a.mp3\nContent-Length: 0\n\n")
        val last = run(spec(), net)
        assertEquals(FailureKind.unsafeLink, (last as NativeEvent.Failed).kind)
        assertEquals(1, net.exchanges.size)
        assertFalse(net.lookups.contains("evil.com"))
    }

    @Test
    fun everyHopIsCheckedAgainstHttpsPortAndAddresses() {
        for (location in listOf("http://librivox.org/a", "https://librivox.org:8443/a", "https://127.0.0.1/a", "https://user@librivox.org/a", "ftp://librivox.org/a")) {
            val net = FakeNet(mapOf("librivox.org" to listOf(public)))
            net.responses.add("HTTP/1.1 301 Moved\nLocation: $location\nContent-Length: 0\n\n")
            val last = run(spec(), net)
            assertTrue("$location: $last", last is NativeEvent.Failed && last.kind == FailureKind.unsafeLink)
            assertEquals(location, 1, net.exchanges.size)
        }
        // An allowlisted redirect target that resolves to a private address.
        val net = FakeNet(mapOf("librivox.org" to listOf(public), "ia1.archive.org" to listOf("192.168.0.2")))
        net.responses.add("HTTP/1.1 307 Temporary\nLocation: https://ia1.archive.org/a\nContent-Length: 0\n\n")
        val last = run(spec(), net)
        assertEquals(FailureKind.unsafeLink, (last as NativeEvent.Failed).kind)
        assertEquals(1, net.exchanges.size)
    }

    /** `*`, any public website: other hosts are followed, every other rule stays. */
    @Test
    fun anyWebsiteKeepsEveryOtherRule() {
        val any = listOf("*")
        // Every run starts without the part file of the one before.
        fun fresh(s: TransferSpec) = s.also { it.partFile.delete() }
        val good = FakeNet(mapOf("librivox.org" to listOf(public), "x7.cdn.net" to listOf(public)))
        good.responses.add("HTTP/1.1 302 Found\nLocation: https://x7.cdn.net/a\nContent-Length: 0\n\n")
        good.bodies.add(ByteArray(0))
        good.responses.add(ok("0123456789"))
        good.bodies.add("0123456789".toByteArray())
        val done = run(spec(allowlist = any, headers = mapOf("authorization" to "Bearer secret", "cookie" to "c=1")), good)
        assertEquals(NativeEvent.Completed(10), done)
        assertEquals("x7.cdn.net", good.exchanges[1].host)
        val sent = good.exchanges[1].head.headers.map { it.first }
        assertFalse(sent.contains("authorization"))
        assertFalse(sent.contains("cookie"))

        for (bad in listOf("10.0.0.1", "127.0.0.1", "169.254.169.254", "100.64.0.1", "224.0.0.1", "0.0.0.0", "::1", "::ffff:192.168.1.1", "64:ff9b::a00:1")) {
            val net = FakeNet(mapOf("librivox.org" to listOf(public), "nas.example.net" to listOf(public, bad)))
            net.responses.add("HTTP/1.1 302 Found\nLocation: https://nas.example.net/a\nContent-Length: 0\n\n")
            val last = run(fresh(spec(allowlist = any)), net)
            assertTrue("$bad: $last", last is NativeEvent.Failed && last.kind == FailureKind.unsafeLink)
            assertEquals(bad, 1, net.exchanges.size)
        }
        for (location in listOf("http://x7.cdn.net/a", "https://x7.cdn.net:8443/a", "https://user@x7.cdn.net/a", "https://8.8.8.8/a", "https://2130706433/a", "https://localhost/a", "https://printer/a", "https://nas.local/a", "https://mock-store.golpo.test/a")) {
            val net = FakeNet(mapOf("librivox.org" to listOf(public)))
            net.responses.add("HTTP/1.1 302 Found\nLocation: $location\nContent-Length: 0\n\n")
            val last = run(fresh(spec(allowlist = any)), net)
            assertTrue("$location: $last", last is NativeEvent.Failed && last.kind == FailureKind.unsafeLink)
            assertEquals(location, listOf("librivox.org"), net.lookups)
        }
        val loop = FakeNet(mapOf("librivox.org" to listOf(public)))
        repeat(10) { loop.responses.add("HTTP/1.1 302 Found\nLocation: /a.mp3\nContent-Length: 0\n\n") }
        assertEquals(NativeEvent.Failed(FailureKind.unknown, "too many redirects"), run(fresh(spec(allowlist = any)), loop))
        assertEquals(NativeTransferLimits.MAX_TRANSFER_REDIRECTS + 1, loop.exchanges.size)
    }

    @Test
    fun redirectLimitAndLoops() {
        val net = FakeNet(mapOf("librivox.org" to listOf(public)))
        repeat(10) { net.responses.add("HTTP/1.1 302 Found\nLocation: /a.mp3\nContent-Length: 0\n\n") }
        val last = run(spec(), net)
        assertEquals(NativeEvent.Failed(FailureKind.unknown, "too many redirects"), last)
        // The first request and 5 redirect hops.
        assertEquals(NativeTransferLimits.MAX_TRANSFER_REDIRECTS + 1, net.exchanges.size)
        // Every hop resolved again and checked again.
        assertEquals(NativeTransferLimits.MAX_TRANSFER_REDIRECTS + 1, net.lookups.size)
    }

    @Test
    fun headersStayOnTheirOrigin() {
        val net = FakeNet(mapOf("librivox.org" to listOf(public), "ia1.archive.org" to listOf(public)))
        net.responses.add("HTTP/1.1 302 Found\nLocation: https://ia1.archive.org/a\nContent-Length: 0\n\n")
        net.bodies.add(ByteArray(0))
        net.responses.add(ok("0123456789"))
        net.bodies.add("0123456789".toByteArray())
        val last = run(spec(headers = mapOf("authorization" to "Bearer secret", "cookie" to "c=1")), net)
        assertEquals(NativeEvent.Completed(10), last)
        val first = net.exchanges[0].head.headers.map { it.first }
        val second = net.exchanges[1].head.headers.map { it.first }
        assertTrue(first.contains("authorization"))
        assertFalse(second.contains("authorization"))
        assertFalse(second.contains("cookie"))
        assertEquals("ia1.archive.org", net.exchanges[1].host)
    }

    @Test
    fun resumesWithRangeAndIfRange() {
        val s = spec(etag = "\"v1\"")
        s.partFile.parentFile!!.mkdirs()
        s.partFile.writeBytes("01234".toByteArray())
        val net = FakeNet(mapOf("librivox.org" to listOf(public)))
        net.responses.add("HTTP/1.1 206 Partial\nContent-Range: bytes 5-9/10\nContent-Length: 5\nETag: \"v1\"\n\n")
        net.bodies.add("56789".toByteArray())
        assertEquals(NativeEvent.Completed(10), run(s, net))
        val headers = net.exchanges.single().head.headers.toMap()
        assertEquals("bytes=5-", headers["Range"])
        assertEquals("\"v1\"", headers["If-Range"])
        assertArrayEquals("0123456789".toByteArray(), s.partFile.readBytes())
    }

    @Test
    fun ignoredRangeRestartsFromZero() {
        val s = spec(etag = "\"v1\"")
        s.partFile.parentFile!!.mkdirs()
        s.partFile.writeBytes("xxxxx".toByteArray())
        val net = FakeNet(mapOf("librivox.org" to listOf(public)))
        net.responses.add(ok("0123456789", "ETag: \"v2\"\n"))
        net.bodies.add("0123456789".toByteArray())
        val events = ArrayList<NativeEvent>()
        assertEquals(NativeEvent.Completed(10), run(s, net, events))
        assertTrue(events.contains(NativeEvent.Restarted))
        assertArrayEquals("0123456789".toByteArray(), s.partFile.readBytes())
    }

    @Test
    fun tooMuchDataAbortsAndDeletesThePart() {
        val s = spec(size = 4)
        val net = FakeNet(mapOf("librivox.org" to listOf(public)))
        net.responses.add(ok("0123456789"))
        net.bodies.add("0123456789".toByteArray())
        val last = run(s, net)
        assertEquals(FailureKind.tooMuchData, (last as NativeEvent.Failed).kind)
        assertFalse(s.partFile.exists())
    }

    @Test
    fun statusesMapToTheCoreKinds() {
        val cases = mapOf(
            "401" to FailureKind.linkRejected,
            "403" to FailureKind.linkRejected,
            "410" to FailureKind.linkRejected,
            "404" to FailureKind.notFound,
            "500" to FailureKind.server,
        )
        for ((code, kind) in cases) {
            val net = FakeNet(mapOf("librivox.org" to listOf(public)))
            repeat(10) { net.responses.add("HTTP/1.1 $code X\nContent-Length: 0\n\n") }
            val last = run(spec(), net)
            assertEquals(code, kind, (last as NativeEvent.Failed).kind)
        }
        // DNS failure is a network error, retried, never a refusal.
        val net = FakeNet(emptyMap())
        val last = run(spec(), net)
        assertEquals(FailureKind.network, (last as NativeEvent.Failed).kind)
        assertEquals(NativeTransferLimits.MAX_TRANSFER_RETRIES + 1, net.lookups.size)
    }

    @Test
    fun retryDelaysMatchDart() {
        assertEquals(listOf(2000L, 4000L, 8000L, 16000L, 32000L, null), (1..6).map { transferRetryDelayMs(it) })
        assertEquals(10_000L, transferRetryDelayMs(1, 10_000))
        assertEquals(null, transferRetryDelayMs(1, 6 * 60 * 1000))
    }

    @Test
    fun chunkedBodies() {
        val raw = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nabcd\r\n2;x=y\r\nef\r\n0\r\nT: v\r\n\r\n"
        val r = Http1.readResponse(ByteArrayInputStream(raw.toByteArray()), Closeable {})
        assertEquals(-1L, r.contentLength)
        assertEquals("abcdef", String(r.body.readBytes()))
        for (bad in listOf(
            "HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip\r\n\r\n",
            "HTTP/1.1 200 OK\r\n folded\r\n\r\n",
            "HTTP/2 200\r\n\r\n",
        )) {
            try {
                Http1.readResponse(ByteArrayInputStream(bad.toByteArray()), Closeable {})
                throw AssertionError("accepted $bad")
            } catch (e: ProtocolException) {
                // Expected.
            }
        }
    }

    @Test
    fun requestsCannotBeSplit() {
        val out = java.io.ByteArrayOutputStream()
        try {
            Http1.writeRequest(out, RequestHead("librivox.org", "/a", listOf("x" to "a\r\nb: c")))
            throw AssertionError("wrote a split request")
        } catch (e: ProtocolException) {
            assertEquals(0, out.size())
        }
    }
}
