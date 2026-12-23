package me.nafiulis.golpo.downloads

import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.Closeable
import java.io.File
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.util.Collections
import kotlin.concurrent.thread

/**
 * The transfer loop and the HTTP/1.1 client over real sockets against a
 * local server that answers like archive.org: a redirect chain from
 * `archive.org` to a data node, a relative `Location`, chunked bodies,
 * `Connection: close` bodies without a length. TLS is the platform's and is
 * not in a JVM test; the transport here is the same code minus TLS.
 */
class SocketTransferTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val server = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
    private val requests: MutableList<String> = Collections.synchronizedList(ArrayList())
    private val answers = ArrayDeque<ByteArray>()

    init {
        thread(isDaemon = true) {
            while (!server.isClosed) {
                val socket = try {
                    server.accept()
                } catch (e: Exception) {
                    break
                }
                socket.use { s ->
                    val head = StringBuilder()
                    val input = s.getInputStream()
                    while (!head.endsWith("\r\n\r\n")) {
                        val b = input.read()
                        if (b < 0) break
                        head.append(b.toChar())
                    }
                    requests.add(head.toString())
                    val answer = synchronized(answers) { answers.removeFirstOrNull() } ?: return@use
                    s.getOutputStream().write(answer)
                    s.getOutputStream().flush()
                }
            }
        }
    }

    @After
    fun close() = server.close()

    private fun answer(text: String, body: ByteArray = ByteArray(0)) {
        synchronized(answers) { answers.add(text.replace("\n", "\r\n").toByteArray(Charsets.ISO_8859_1) + body) }
    }

    /** Every vetted address is "connected" to the local server instead. */
    private val local = HopTransport { _, addresses, head, onOpen: (Closeable) -> Unit ->
        require(addresses.isNotEmpty())
        val socket = Socket()
        onOpen(socket)
        socket.connect(InetSocketAddress(InetAddress.getLoopbackAddress(), server.localPort), 5000)
        socket.soTimeout = 5000
        Http1.writeRequest(socket.getOutputStream(), head)
        Http1.readResponse(socket.getInputStream(), socket)
    }

    /** Dual stack, IPv6 first, as a tablet on IPv6 Wi-Fi resolves. */
    private val dualStack = HostResolver {
        listOf(InetAddress.getByName("2606:4700:4700::1111"), InetAddress.getByName("93.184.216.34"))
    }

    private fun spec(size: Long) = TransferSpec(
        entryId = "e1",
        ordinal = 0,
        url = URI("https://archive.org/download/beacon/01.mp3"),
        partFile = StagingDirectory(File(temp.root, "Downloads")).partFile("e1", 0),
        expectedBytes = size,
        maxBytesWhenUnknown = null,
        headers = mapOf("authorization" to "Bearer t"),
        etag = null,
        lastModified = null,
        allowlist = Allowlist.parse(listOf("archive.org", "*.us.archive.org"))!!,
        title = "Beacon",
        unmeteredOnly = false,
    )

    private fun run(spec: TransferSpec): NativeEvent = runBlocking {
        RangeTransfer(spec, HopPolicy(dualStack), local, emit = {}, sleep = {}).run()
    }

    @Test
    fun archiveOrgRedirectChainWithChunkedBody() {
        val body = ByteArray(3000) { (it % 251).toByte() }
        answer("HTTP/1.1 302 Found\nLocation: https://ia800500.us.archive.org/12/items/beacon/01.mp3\nContent-Length: 0\n\n")
        answer("HTTP/1.1 302 Found\nLocation: /13/items/beacon/01.mp3\nContent-Length: 0\n\n")
        val bytes = java.io.ByteArrayOutputStream()
        for (start in body.indices step 1000) {
            bytes.write("3e8\r\n".toByteArray())
            bytes.write(body, start, 1000)
            bytes.write("\r\n".toByteArray())
        }
        bytes.write("0\r\n\r\n".toByteArray())
        answer("HTTP/1.1 200 OK\nTransfer-Encoding: chunked\nConnection: close\nETag: \"x\"\n\n", bytes.toByteArray())
        val s = spec(3000)
        assertEquals(NativeEvent.Completed(3000), run(s))
        assertArrayEquals(body, s.partFile.readBytes())
        assertEquals(3, requests.size)
        assertTrue(requests[0], requests[0].startsWith("GET /download/beacon/01.mp3 HTTP/1.1\r\nHost: archive.org\r\n"))
        assertTrue(requests[0], requests[0].contains("authorization: Bearer t"))
        assertTrue(requests[1], requests[1].contains("Host: ia800500.us.archive.org"))
        assertTrue(requests[2], requests[2].startsWith("GET /13/items/beacon/01.mp3 HTTP/1.1"))
        assertTrue("no Authorization to the data node", !requests[1].contains("authorization") && !requests[2].contains("authorization"))
    }

    @Test
    fun bodyUntilConnectionClose() {
        val body = ByteArray(500) { 1 }
        answer("HTTP/1.1 200 OK\nConnection: close\n\n", body)
        val s = spec(500)
        assertEquals(NativeEvent.Completed(500), run(s))
        assertEquals(500L, s.partFile.length())
    }

    @Test
    fun shortBodyIsRetriedAndResumed() {
        answer("HTTP/1.1 200 OK\nContent-Length: 10\nETag: \"v\"\n\n", "01234".toByteArray())
        answer("HTTP/1.1 206 Partial\nContent-Range: bytes 5-9/10\nContent-Length: 5\nETag: \"v\"\n\n", "56789".toByteArray())
        val s = spec(10)
        assertEquals(NativeEvent.Completed(10), run(s))
        assertArrayEquals("0123456789".toByteArray(), s.partFile.readBytes())
        assertTrue(requests[1], requests[1].contains("Range: bytes=5-") && requests[1].contains("If-Range: \"v\""))
    }
}
