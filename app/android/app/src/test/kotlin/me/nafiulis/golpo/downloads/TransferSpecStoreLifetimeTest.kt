package me.nafiulis.golpo.downloads

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.URI
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * DBR-206 (add-librivox-debrid design D9): a TorBox link carries the
 * listener's key as `?token=`, and the Android request store keeps the
 * current file's request at rest. This drives the real lifetime code
 * ([runStored] for the end of a transfer, [forgetStopped] for pause, cancel
 * and plugin removal, which reaches Android as a cancel) over the real
 * store and then looks at the real directory: the stored file must be GONE,
 * not merely unreadable, and no `.tmp` may be left. Every proof starts with
 * a control: the request is stored and readable just before the event.
 *
 * Not provable here: the Keystore itself (a device), WorkManager's own
 * cancellation, and that the production call sites pass the right
 * arguments (a code review; `TransferWorker.work` and `DownloadsChannel.stop`
 * are the only two).
 */
class TransferSpecStoreLifetimeTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val key = "TEST-KEY"
    private val host = "nexus-1.weur.tb-cdn.st"
    private val staging by lazy { StagingDirectory(File(temp.root, "Downloads")) }
    private val dir by lazy { File(temp.root, "golpo-transfer-requests") }

    /** AES-256-GCM in the same layout as the Keystore sealer, with a throwaway key. */
    private class AesSealer : RequestSealer {
        private val secret = SecretKeySpec(ByteArray(32).also { SecureRandom().nextBytes(it) }, "AES")

        override fun seal(plain: ByteArray): ByteArray {
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.ENCRYPT_MODE, secret)
            return byteArrayOf(c.iv.size.toByte()) + c.iv + c.doFinal(plain)
        }

        override fun open(sealed: ByteArray): ByteArray {
            val n = sealed[0].toInt() and 0xFF
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(128, sealed.copyOfRange(1, 1 + n)))
            return c.doFinal(sealed, 1 + n, sealed.size - 1 - n)
        }
    }

    private object Plain : RequestSealer {
        override fun seal(plain: ByteArray) = plain
        override fun open(sealed: ByteArray) = sealed
    }

    /** `org.json` is a stub on the JVM: a plain JSON writer and the test reader stand in. */
    private object TestCodec : RequestCodec {
        override fun encode(map: Map<String, Any?>) = write(map).toByteArray(Charsets.UTF_8)

        @Suppress("UNCHECKED_CAST")
        override fun decode(bytes: ByteArray) = TestJson.parse(String(bytes, Charsets.UTF_8)) as Map<String, Any?>

        private fun write(v: Any?): String = when (v) {
            null -> "null"
            is Map<*, *> -> v.entries.joinToString(",", "{", "}") { "${write(it.key.toString())}:${write(it.value)}" }
            is List<*> -> v.joinToString(",", "[", "]") { write(it) }
            is String -> "\"" + v.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
            else -> v.toString()
        }
    }

    private val store by lazy { TransferSpecStore(dir, AesSealer(), TestCodec) }

    private fun spec(entry: String, ordinal: Int = 0) = TransferSpec(
        entryId = entry,
        ordinal = ordinal,
        url = URI("https://$host/dl?token=$key&file_id=1"),
        partFile = staging.partFile(entry, ordinal),
        expectedBytes = 10,
        maxBytesWhenUnknown = null,
        headers = emptyMap(),
        etag = null,
        lastModified = null,
        allowlist = Allowlist.parse(listOf("*.weur.tb-cdn.st"))!!,
        title = "Beacon",
        unmeteredOnly = false,
    )

    private fun saved(entry: String, ordinal: Int = 0): TransferSpec {
        val s = spec(entry, ordinal)
        store.save(s)
        // Control: stored, and readable back with the sentinel in its URL.
        assertTrue("stored", File(dir, "$entry.$ordinal.bin").isFile)
        assertTrue(store.load(s.id, staging)!!.url.toString().contains(key))
        return s
    }

    private fun assertNothingStored(what: String) {
        val left = dir.listFiles()?.map { it.name } ?: emptyList()
        assertEquals("$what: the store directory holds no file", emptyList<String>(), left)
    }

    private class FakeNet : HostResolver, HopTransport {
        val responses = ArrayDeque<String>()
        var failWith: Throwable? = null

        override fun lookup(host: String): List<InetAddress> = listOf(InetAddress.getByName("93.184.216.34"))

        override fun exchange(
            host: String,
            addresses: List<InetAddress>,
            head: RequestHead,
            onOpen: (Closeable) -> Unit,
        ): HttpResponse {
            failWith?.let { throw it }
            val text = responses.removeFirst()
            val body = if (text.startsWith("HTTP/1.1 200")) "0123456789".toByteArray() else ByteArray(0)
            val raw = text.replace("\n", "\r\n").toByteArray(Charsets.ISO_8859_1) + body
            return Http1.readResponse(ByteArrayInputStream(raw), Closeable {})
        }
    }

    private fun runWith(net: FakeNet, s: TransferSpec): StoredRun = runBlocking {
        runStored(s.id, store, staging) { spec ->
            RangeTransfer(spec, HopPolicy(net), net, emit = {}, sleep = {}).run()
        }
    }

    @Test
    fun deletedAfterDone() {
        val s = saved("done1")
        val net = FakeNet().also { it.responses.add("HTTP/1.1 200 OK\nContent-Length: 10\n\n") }
        val r = runWith(net, s) as StoredRun.Ended
        assertEquals(NativeEvent.Completed(10), r.event)
        assertNothingStored("after done")
    }

    @Test
    fun deletedAfterA403() {
        val s = saved("f403")
        val net = FakeNet().also { it.responses.add("HTTP/1.1 403 Forbidden\nContent-Length: 0\n\n") }
        val r = runWith(net, s) as StoredRun.Ended
        assertTrue(r.event is NativeEvent.Failed)
        assertNothingStored("after a 403")
    }

    @Test
    fun deletedAfterARefusedRedirect() {
        val s = saved("redir")
        val net = FakeNet().also {
            it.responses.add("HTTP/1.1 302 Found\nLocation: https://archive.org/a.mp3\nContent-Length: 0\n\n")
        }
        val r = runWith(net, s) as StoredRun.Ended
        assertEquals(FailureKind.unsafeLink, (r.event as NativeEvent.Failed).kind)
        assertNothingStored("after a refused redirect")
    }

    @Test
    fun deletedAfterANetworkFailure() {
        val s = saved("net1")
        val net = FakeNet().also { it.failWith = IOException("connection refused") }
        val r = runWith(net, s) as StoredRun.Ended
        assertTrue(r.event is NativeEvent.Failed)
        assertNothingStored("after a network failure")
    }

    @Test
    fun deletedAfterAnUnexpectedException() {
        val s = saved("boom")
        try {
            runBlocking { runStored(s.id, store, staging) { throw IllegalStateException("boom") } }
            fail("expected the exception")
        } catch (e: IllegalStateException) {
            // rethrown for the worker's own failure report
        }
        assertNothingStored("after an unexpected exception")
    }

    @Test
    fun keptWhenTheSystemStopsTheWorkAndDeletedByTheCancelThatFollows() {
        val s = saved("stop1")
        try {
            runBlocking { runStored(s.id, store, staging) { throw CancellationException("stopped") } }
            fail("expected the cancellation")
        } catch (e: CancellationException) {
            // WorkManager runs the work again: the request must survive for the resume.
        }
        assertNotNull("kept for the resume", store.load(s.id, staging))
        forgetStopped(store, staging, s.id, deletePart = true)
        assertNothingStored("after the user's cancel")
    }

    @Test
    fun unreadableFileIsDeletedNotLeftBehind() {
        dir.mkdirs()
        val file = File(dir, "bad1.0.bin")
        file.writeBytes(byteArrayOf(1, 2, 3))
        val r = runBlocking { runStored("bad1/0", store, staging) { error("never runs") } }
        assertTrue(r is StoredRun.Missing)
        assertFalse(file.exists())
        assertNothingStored("after an unreadable request")
    }

    @Test
    fun deletedAfterPauseAndPartFileKept() {
        val s = saved("pause1")
        s.partFile.parentFile!!.mkdirs()
        s.partFile.writeText("abc")
        forgetStopped(store, staging, s.id, deletePart = false)
        assertNothingStored("after pause")
        assertTrue("a pause keeps the bytes", s.partFile.isFile)
    }

    @Test
    fun deletedAfterCancelAndAfterPluginRemoval() {
        // Plugin removal cancels each of the plugin's downloads in Dart, and
        // every cancel reaches Android as `stop(id, deletePart = true)`.
        val a = saved("plugA", 0)
        val b = saved("plugA", 1)
        val other = saved("plugB", 0)
        a.partFile.parentFile!!.mkdirs()
        a.partFile.writeText("abc")
        forgetStopped(store, staging, a.id, deletePart = true)
        assertFalse(a.partFile.exists())
        assertEquals("only that file's request goes", listOf("plugA.1.bin", "plugB.0.bin"), dir.list()!!.sorted())
        forgetStopped(store, staging, b.id, deletePart = true)
        forgetStopped(store, staging, other.id, deletePart = true)
        assertNothingStored("after cancel and plugin removal")
    }

    @Test
    fun aLeftoverTempFileFromADiedSaveIsDeletedToo() {
        val s = saved("tmp1")
        File(dir, "tmp1.0.bin.tmp").writeBytes(byteArrayOf(9))
        forgetStopped(store, staging, s.id, deletePart = false)
        assertNothingStored("with a leftover .tmp")
    }

    @Test
    fun atRestTheFileHoldsNoPlainUrl_andTheDetectorCanFail() {
        val s = spec("rest1")
        store.save(s)
        val sealed = File(dir, "rest1.0.bin").readBytes().toString(Charsets.ISO_8859_1)
        assertFalse(sealed.contains(key))
        assertFalse(sealed.contains(host))
        // Negative control: with no encryption the same check finds both.
        val plainStore = TransferSpecStore(File(temp.root, "plain"), Plain, TestCodec)
        plainStore.save(s)
        val plain = File(temp.root, "plain/rest1.0.bin").readText()
        assertTrue(plain.contains(key) && plain.contains(host))
    }
}
