package me.nafiulis.golpo.downloads

import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.URI
import java.net.URLEncoder
import java.util.Base64
import javax.net.ssl.SSLException
import javax.net.ssl.SSLPeerUnverifiedException

/**
 * DBR-207 (add-librivox-debrid design D10): a TorBox link carries the
 * listener's key as `?token=`, and no `GolpoTransfer` line may show it.
 *
 * Drives the real [RangeTransfer] (its `log` is what [TransferWorker] wires
 * to [TransferLog.i]) over a fake network through success (also after a
 * same-domain redirect), a 403, a refused redirect whose `Location` carries
 * the token, and failures whose exception messages hold the whole link.
 * Each flow runs once with the allowlist the manager gives a secret-bearing
 * file (narrowed to `*.weur.tb-cdn.st`, "registered") and once with the
 * plugin's whole list ("not registered"): the native engine never sees the
 * plugin's secret registry, so both halves prove its own rules. Every line,
 * every event (and its `detail`, which reaches Dart and WorkManager's output
 * data) and what [TransferLog.describe] makes of each thrown exception are
 * searched for two sentinels in every form a path could write them.
 *
 * The call sites this JVM test cannot run ([DownloadsChannel],
 * [TransferWorker], [PinnedTlsTransport], [TransferSelfTest]: they need an
 * Android context) are pinned by source: every value interpolated into a
 * `GolpoTransfer` line is in a reviewed list, so a new `$url` fails here.
 *
 * Controls: the scan finds both sentinels in a line that prints the link,
 * and in the raw exception messages the engine was given.
 */
class TransferLogLeakTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val sentinels = listOf("SENTINEL-7f3a", "TEST KEY/b+c=9&x?y")
    private val narrowed = listOf("*.weur.tb-cdn.st")
    private val whole = listOf("librivox.org", "archive.org", "*.archive.org", "*.energycdn.com", "*.weur.tb-cdn.st")

    private val captured = mutableListOf<String>()
    private lateinit var savedSink: (String) -> Unit

    @Before
    fun captureSink() {
        savedSink = TransferLog.sink
        TransferLog.sink = { captured.add(it) }
    }

    @After
    fun restoreSink() {
        TransferLog.sink = savedSink
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")

    private fun link(host: String, s: String) = "https://$host/dl/f1.mp3?token=${enc(s)}&file_id=1"

    /** The forms of [s] a path could write: raw, percent (both cases), form, base64(url) at 3 alignments, hex. */
    private fun forms(s: String): Map<String, String> {
        val bytes = s.toByteArray(Charsets.UTF_8)
        val hex = bytes.joinToString("") { "%02x".format(it) }
        val percent = enc(s)
        val out = linkedMapOf(
            "raw" to s,
            "percent" to percent,
            "percent-lower" to Regex("%[0-9A-F]{2}").replace(percent) { it.value.lowercase() },
            "form" to URLEncoder.encode(s, "UTF-8"),
            "hex" to hex,
            "HEX" to hex.uppercase(),
        )
        for (k in 0 until 3) {
            val padded = ByteArray(k) { 0x41 } + bytes
            val start = (k * 8 + 5) / 6
            val end = (padded.size * 8) / 6
            out["base64+$k"] = Base64.getEncoder().encodeToString(padded).substring(start, end)
            out["base64url+$k"] = Base64.getUrlEncoder().encodeToString(padded).substring(start, end)
        }
        return out
    }

    /** `sentinel/form` for every form of a sentinel found in [text]. */
    private fun find(text: String): List<String> = sentinels.flatMap { s ->
        forms(s).filter { it.value.length >= 6 && text.contains(it.value) }.map { "$s/${it.key}" }
    }

    private class FakeNet : HostResolver, HopTransport {
        val responses = ArrayDeque<String>()
        var failWith: Throwable? = null
        var lookupFailure: IOException? = null
        val hosts = mutableListOf<String>()

        override fun lookup(host: String): List<InetAddress> {
            lookupFailure?.let { throw it }
            return listOf(InetAddress.getByName("93.184.216.34"))
        }

        override fun exchange(
            host: String,
            addresses: List<InetAddress>,
            head: RequestHead,
            onOpen: (Closeable) -> Unit,
        ): HttpResponse {
            hosts.add(host)
            failWith?.let { throw it }
            val text = responses.removeFirst()
            val body = if (text.startsWith("HTTP/1.1 200")) "0123456789".toByteArray() else ByteArray(0)
            val raw = text.replace("\n", "\r\n").toByteArray(Charsets.ISO_8859_1) + body
            return Http1.readResponse(ByteArrayInputStream(raw), Closeable {})
        }
    }

    private fun spec(s: String, allowlist: List<String>) = TransferSpec(
        entryId = "leak1",
        ordinal = 0,
        url = URI(link("nexus-1.weur.tb-cdn.st", s)),
        partFile = File(temp.root, "Downloads/leak1/0.part"),
        expectedBytes = 10,
        maxBytesWhenUnknown = null,
        headers = emptyMap(),
        etag = null,
        lastModified = null,
        allowlist = Allowlist.parse(allowlist)!!,
        title = "Beacon",
        unmeteredOnly = false,
    )

    /** One run; returns every text it produced: log lines, events and their details. */
    private fun run(s: String, allowlist: List<String>, net: FakeNet): Pair<NativeEvent, List<String>> {
        File(temp.root, "Downloads/leak1/0.part").delete()
        val out = mutableListOf<String>()
        val transfer = spec(s, allowlist)
        // Control: the request itself does carry the sentinel (where it must be).
        assertTrue(find(transfer.url.toString()).isNotEmpty())
        val last = runBlocking {
            RangeTransfer(
                transfer,
                HopPolicy(net),
                net,
                emit = { e ->
                    out.add(e.toString())
                    if (e is NativeEvent.Failed) out.add(e.detail)
                },
                sleep = {},
                log = TransferLog::i,
            ).run()
        }
        out.addAll(captured)
        captured.clear()
        return last to out
    }

    private fun assertClean(what: String, texts: List<String>) {
        assertTrue("$what produced log lines", texts.isNotEmpty())
        for (t in texts) assertEquals("$what: $t", emptyList<String>(), find(t))
    }

    private val cases = listOf("registered" to narrowed, "not registered" to whole)

    @Test
    fun success_andASameDomainRedirect_logNoToken() {
        for (s in sentinels) for ((name, list) in cases) {
            val net = FakeNet().also { it.responses.add("HTTP/1.1 200 OK\nContent-Length: 10\n\n") }
            val (last, texts) = run(s, list, net)
            assertEquals(NativeEvent.Completed(10), last)
            assertClean("success, $name", texts)

            val hop = FakeNet().also {
                it.responses.add(
                    "HTTP/1.1 302 Found\nLocation: ${link("nexus-2.weur.tb-cdn.st", s)}\nContent-Length: 0\n\n",
                )
                it.responses.add("HTTP/1.1 200 OK\nContent-Length: 10\n\n")
            }
            val (viaHop, hopTexts) = run(s, list, hop)
            assertEquals(NativeEvent.Completed(10), viaHop)
            assertEquals(listOf("nexus-1.weur.tb-cdn.st", "nexus-2.weur.tb-cdn.st"), hop.hosts)
            assertTrue(hopTexts.any { it.contains("redirect to nexus-2.weur.tb-cdn.st") })
            assertClean("success after a redirect, $name", hopTexts)
        }
    }

    @Test
    fun a403_logsNoToken() {
        for (s in sentinels) for ((name, list) in cases) {
            val net = FakeNet().also { it.responses.add("HTTP/1.1 403 Forbidden\nContent-Length: 0\n\n") }
            val (last, texts) = run(s, list, net)
            assertEquals(FailureKind.linkRejected, (last as NativeEvent.Failed).kind)
            assertClean("403, $name", texts)
        }
    }

    @Test
    fun aRefusedRedirect_whoseLocationCarriesTheToken_logsNoToken() {
        for (s in sentinels) for ((name, list) in cases) {
            // Narrowed: archive.org is on the plugin's list but off TorBox's
            // domain. Whole list: a host on no list.
            val target = if (list == narrowed) "archive.org" else "off-list.example"
            val net = FakeNet().also {
                it.responses.add("HTTP/1.1 302 Found\nLocation: ${link(target, s)}\nContent-Length: 0\n\n")
            }
            val (last, texts) = run(s, list, net)
            assertEquals(FailureKind.unsafeLink, (last as NativeEvent.Failed).kind)
            assertEquals("no request to the refused host", listOf("nexus-1.weur.tb-cdn.st"), net.hosts)
            assertTrue(texts.any { it.contains("hop 1 to $target: refused") })
            assertClean("refused redirect, $name", texts)
        }
    }

    /** Exception messages that hold the link, the query or the bare value, as libraries write them. */
    private fun hostile(s: String): List<Throwable> {
        val url = link("nexus-1.weur.tb-cdn.st", s)
        return listOf(
            IOException("unexpected end of stream on $url"),
            IOException("Illegal character in query at index 52: token=$s"),
            IOException("?token=${enc(s)}&file_id=1"),
            IOException("bad answer for token: $s"),
            IOException("api key=$s"),
            SSLException("Read error on $url", IOException("closed for ${URI(url).rawQuery}")),
            SSLPeerUnverifiedException("Hostname nexus-1.weur.tb-cdn.st not verified for $url"),
        )
    }

    @Test
    fun failures_whoseExceptionsHoldTheLink_logNoToken() {
        for (s in sentinels) for ((name, list) in cases) for (e in hostile(s)) {
            // Control: the message given to the engine does hold a sentinel.
            assertTrue("control: ${e.message}", find("${e.message} ${e.cause?.message}").isNotEmpty())
            val net = FakeNet().also { it.failWith = e }
            val (last, texts) = run(s, list, net)
            assertTrue(last is NativeEvent.Failed)
            assertClean("failure ${e.javaClass.simpleName}, $name", texts)
            // What TransferWorker and DownloadsChannel log for an exception.
            assertClean("describe ${e.javaClass.simpleName}", listOf(TransferLog.describe(e)))

            val lookup = FakeNet().also { it.lookupFailure = IOException("Unable to resolve host for ${e.message}") }
            val (lookupLast, lookupTexts) = run(s, list, lookup)
            assertEquals(FailureKind.network, (lookupLast as NativeEvent.Failed).kind)
            assertClean("lookup failure, $name", lookupTexts)
        }
    }

    @Test
    fun control_theScanFindsEveryFormInALineThatPrintsTheLink() {
        for (s in sentinels) {
            val transfer = spec(s, narrowed)
            TransferLog.i("${transfer.id}: GET ${transfer.url}")
            TransferLog.i("${transfer.id}: spec $transfer")
            val line = captured.joinToString("\n")
            captured.clear()
            assertTrue("control (link): $line", find(line).any { it.startsWith("$s/") })
            for ((form, value) in forms(s)) {
                if (value.length < 6) continue
                assertTrue("control ($form)", find("x $value y").contains("$s/$form"))
            }
        }
    }

    // ---------------------------------------------------------------- source

    /** The reviewed values interpolated into `GolpoTransfer` lines: ids, host names, counts, kinds, fixed texts. */
    private val reviewed = setOf(
        "id", "spec.id", "method", "event.detail", "event.bytes", "event.kind.name", "length", "spec.expectedBytes",
        "spec.url.host", "url.host", "allowed.target.host", "target.host", "failures", "wait", "hop",
        "outcome.kind.name", "outcome.detail", "decision.reason", "response.status", "stage", "detail",
        "e.message", "runAttemptCount + 1", "stopReasonText()", "idText(args)", "line",
        "if (deletePart) \"cancel\" else \"stop\"",
        "out.joinToString { \"\${it[\"id\"]}\" }.ifEmpty { \"none\" }",
        // One work per entry (task 3.46): an entry id, ordinals, counts, byte counts, a fixed text.
        "entryId", "specs.first().ordinal", "specs.last().ordinal", "files.size", "needed", "free",
        "if (unmeteredOnly) \"unmetered only\" else \"any network\"",
        "if (url == null) \"no url\" else \"host \${UrlRules.parse(url)?.host}\"",
        "allowed.addresses.joinToString(\",\") { if (it is java.net.Inet6Address) \"IPv6\" else \"IPv4\" }",
        "TransferLog.describe(e)", "host", "if (address is java.net.Inet6Address) \"IPv6\" else \"IPv4\"",
        // The self-test's: field NAMES of a round trip, a status, lengths, a flag, a byte count.
        "differing.joinToString()", "it.status", "it.contentLength",
        "it.headers.all(\"transfer-encoding\").isNotEmpty()", "total",
        // The queue notification's (SRD-327): a transfer id, a fixed command
        // name, the router's fixed outcome text, an exception class name.
        "transferId", "command.wire", "routed", "e.javaClass.simpleName",
    )

    /** `TransferLog.i(...)`, `note(...)`, `pass(...)`, `fail(...)` calls and the text of their arguments. */
    private fun logCalls(source: String): List<String> {
        val out = mutableListOf<String>()
        val start = Regex("(?<![A-Za-z0-9_.])(TransferLog\\.i|note|pass|fail)\\(")
        for (m in start.findAll(source)) {
            var depth = 1
            var i = m.range.last + 1
            while (i < source.length && depth > 0) {
                when (source[i]) {
                    '(' -> depth++
                    ')' -> depth--
                }
                i++
            }
            out.add(source.substring(m.range.last + 1, i - 1))
        }
        return out
    }

    /** Every `${...}` (balanced braces) and `$name` of [text]. */
    private fun interpolations(text: String): List<String> {
        val out = mutableListOf<String>()
        var i = 0
        while (i < text.length) {
            if (text[i] == '$' && i + 1 < text.length && text[i + 1] == '{') {
                var depth = 1
                var j = i + 2
                while (j < text.length && depth > 0) {
                    when (text[j]) {
                        '{' -> depth++
                        '}' -> depth--
                    }
                    j++
                }
                out.add(text.substring(i + 2, j - 1))
                i = j
            } else if (text[i] == '$' && i + 1 < text.length && text[i + 1].isLetter()) {
                var j = i + 1
                while (j < text.length && (text[j].isLetterOrDigit() || text[j] == '_')) j++
                out.add(text.substring(i + 1, j))
                i = j
            } else {
                i++
            }
        }
        return out
    }

    private fun sourceDir(): File {
        var dir: File? = File(System.getProperty("user.dir")).absoluteFile
        while (dir != null) {
            val candidate = File(dir, "src/main/kotlin/me/nafiulis/golpo/downloads")
            if (candidate.isDirectory) return candidate
            val nested = File(dir, "app/src/main/kotlin/me/nafiulis/golpo/downloads")
            if (nested.isDirectory) return nested
            dir = dir.parentFile
        }
        error("the downloads sources were not found above ${System.getProperty("user.dir")}")
    }

    @Test
    fun everyValueLoggedByTheTransferCodeIsAReviewedOne() {
        val files = sourceDir().listFiles { f -> f.name.endsWith(".kt") }!!.sortedBy { it.name }
        val seen = mutableSetOf<String>()
        val unreviewed = mutableListOf<String>()
        var calls = 0
        for (f in files) {
            for (args in logCalls(f.readText())) {
                calls++
                for (v in interpolations(args)) {
                    seen.add(v)
                    if (v !in reviewed) unreviewed.add("${f.name}: `$v`")
                }
            }
        }
        assertEquals("values in GolpoTransfer lines that are not reviewed", emptyList<String>(), unreviewed)
        assertTrue("found the log calls ($calls)", calls > 40)
        assertTrue("the url's host is logged, never the url", "spec.url.host" in seen && "spec.url" !in seen)
        // Control: the same check refuses a line that interpolates the link.
        val bad = interpolations(logCalls("TransferLog.i(\"\$id: GET \${spec.url}\")").single())
        assertEquals(listOf("id", "spec.url"), bad)
        assertTrue(bad.any { it !in reviewed })
    }
}
