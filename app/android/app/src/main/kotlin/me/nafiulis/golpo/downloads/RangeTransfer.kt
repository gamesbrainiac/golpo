package me.nafiulis.golpo.downloads

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.InetAddress
import java.net.SocketTimeoutException
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import javax.net.ssl.SSLException
import kotlin.coroutines.coroutineContext

/** `TransferFailureKind` of golpo_core, by its Dart name. */
enum class FailureKind { network, server, linkRejected, notFound, unsafeLink, tooMuchData, storageFull, unknown }

/** What a transfer reports, the native twin of `TransferEvent`. */
sealed class NativeEvent {
    data class Progress(val bytesDone: Long, val etag: String?, val lastModified: String?) : NativeEvent()
    object Restarted : NativeEvent()
    data class Completed(val bytes: Long) : NativeEvent()
    data class Failed(val kind: FailureKind, val detail: String) : NativeEvent()
}

/** Resolves a host name; every address is vetted before any is used. */
fun interface HostResolver {
    /** Throws [IOException] when the lookup fails or times out. */
    fun lookup(host: String): List<InetAddress>
}

/**
 * Opens one connection for one request of one hop: to one of [addresses]
 * (never to the name, so no second lookup happens), TLS verified for
 * [host], and returns the response. [onOpen] receives what to close to
 * abort it from another thread.
 */
fun interface HopTransport {
    fun exchange(
        host: String,
        addresses: List<InetAddress>,
        head: RequestHead,
        onOpen: (Closeable) -> Unit,
    ): HttpResponse
}

/** The vetted connection decision of one hop. */
sealed class HopDecision {
    data class Allowed(val target: CheckedTarget, val addresses: List<InetAddress>) : HopDecision()
    data class Refused(val reason: String) : HopDecision()
}

/**
 * The per-hop policy, the native twin of `SecureTransferPolicy.check`:
 * the URL rules ([UrlRules.check]), then ONE lookup of the normalised host;
 * if ANY address is not public the hop is refused and nothing connects
 * (in a development build, unless [TransferSpec.devHosts] exempts that
 * exact address for that listed name, which the allowlist must name: `*`
 * never reaches a development host);
 * the vetted addresses (at most [NativeTransferLimits.MAX_RESOLVED_ADDRESSES])
 * are the only ones the hop may connect to. A failed or empty lookup is an
 * [IOException] (a network error, retried), never a refusal.
 */
class HopPolicy(private val resolver: HostResolver) {
    fun check(spec: TransferSpec, target: java.net.URI): HopDecision {
        val checked = when (val d = UrlRules.check(target, spec.allowlist)) {
            is UrlDecision.Refused -> return HopDecision.Refused(d.reason)
            is UrlDecision.Allowed -> d.target
        }
        val addresses = resolver.lookup(checked.host)
        if (addresses.isEmpty()) throw IOException("name lookup returned no address")
        // Development builds only: spec.devHosts is null in every other
        // build (add-reference-plugins task 4.19, [AddressExemption]).
        val dev = spec.devHosts?.takeIf { spec.allowlist.namesHost(checked.host) }
        for (a in addresses) {
            val category = AddressRules.classify(a)
            if (category.isPublic) continue
            if (dev != null) {
                if (dev.exempts(checked.host, a)) continue
                if (dev.lists(checked.host)) return HopDecision.Refused(dev.refusal(category))
            }
            return HopDecision.Refused("the host resolved to a ${category.name} address")
        }
        return HopDecision.Allowed(checked, addresses.take(NativeTransferLimits.MAX_RESOLVED_ADDRESSES))
    }
}

/** `transferRetryDelay` of golpo_core, in milliseconds. */
fun transferRetryDelayMs(retry: Int, retryAfterMs: Long? = null): Long? {
    if (retry < 1 || retry > NativeTransferLimits.MAX_TRANSFER_RETRIES) return null
    var backoff = NativeTransferLimits.TRANSFER_RETRY_BASE_MS
    for (i in 1 until retry) {
        backoff *= 2
        if (backoff >= NativeTransferLimits.TRANSFER_RETRY_MAX_DELAY_MS) {
            backoff = NativeTransferLimits.TRANSFER_RETRY_MAX_DELAY_MS
            break
        }
    }
    if (retryAfterMs == null || retryAfterMs <= backoff) return backoff
    return if (retryAfterMs > NativeTransferLimits.MAX_RETRY_AFTER_MS) null else retryAfterMs
}

/** `errno` values meaning a full disk: ENOSPC, EDQUOT. */
private val storageFullMessages = listOf("ENOSPC", "EDQUOT", "No space left")

/**
 * One ranged, resumable transfer with the same rules as the Dart
 * `HttpRangeEngine` (see its library comment; every branch below names the
 * Dart branch it mirrors). Runs until the file is complete, fails, or the
 * coroutine is cancelled (pause or cancel: no event follows, the part file
 * is kept; the caller deletes it on cancel).
 */
class RangeTransfer(
    private val spec: TransferSpec,
    private val policy: HopPolicy,
    private val transport: HopTransport,
    private val emit: (NativeEvent) -> Unit,
    private val nowMs: () -> Long = System::currentTimeMillis,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
    private val progressBytes: Long = NativeTransferLimits.PROGRESS_BYTES,
    /** One line per state change; host names and exception classes only. */
    private val log: (String) -> Unit = {},
) {
    private fun note(line: String) = log("${spec.id}: $line")

    private var length = 0L
    private var etag: String? = spec.etag
    private var lastModified: String? = spec.lastModified
    private var restarts = 0

    /** `_State.ifRange`: a strong ETag, else Last-Modified. */
    private val ifRange: String?
        get() {
            val e = etag
            if (e != null && e.startsWith("\"")) return e
            return lastModified
        }

    private sealed class Outcome {
        object Finished : Outcome()
        data class Fatal(val kind: FailureKind, val detail: String) : Outcome()
        data class Restart(val detail: String) : Outcome()
        data class Retry(val kind: FailureKind, val detail: String, val retryAfterMs: Long? = null) : Outcome()
    }

    /** Runs the transfer; returns its last event (also emitted). */
    suspend fun run(): NativeEvent {
        val event = try {
            spec.partFile.parentFile?.mkdirs()
            RandomAccessFile(spec.partFile, "rw").use { file -> transfer(file) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: IOException) {
            if (isStorageFull(e)) {
                NativeEvent.Failed(FailureKind.storageFull, "no space left for the part file")
            } else {
                NativeEvent.Failed(FailureKind.unknown, "part file error (${e.javaClass.simpleName})")
            }
        }
        coroutineContext.ensureActive()
        if (event is NativeEvent.Failed && event.kind == FailureKind.tooMuchData) spec.partFile.delete()
        when (event) {
            is NativeEvent.Completed -> note("completed, ${event.bytes} bytes")
            is NativeEvent.Failed -> note("failed: ${event.kind.name} (${event.detail})")
            else -> {}
        }
        emit(event)
        return event
    }

    private suspend fun transfer(file: RandomAccessFile): NativeEvent {
        length = file.length()
        if (length > spec.limit ||
            (length > 0 && (spec.unknownSize || length < spec.expectedBytes) && ifRange == null)
        ) {
            truncate(file)
        }
        note("start: part has $length of ${spec.expectedBytes} bytes, host ${spec.url.host}")
        if (!spec.unknownSize && length > 0 && length == spec.expectedBytes) {
            return NativeEvent.Completed(length)
        }
        var failures = 0
        while (true) {
            coroutineContext.ensureActive()
            val before = length
            when (val outcome = attempt(file)) {
                Outcome.Finished -> return NativeEvent.Completed(length)
                is Outcome.Fatal -> return NativeEvent.Failed(outcome.kind, outcome.detail)
                is Outcome.Restart -> {
                    if (++restarts > NativeTransferLimits.MAX_TRANSFER_RESTARTS) {
                        return NativeEvent.Failed(FailureKind.server, "restarted too often (${outcome.detail})")
                    }
                    note("restart from zero: ${outcome.detail}")
                    truncate(file)
                }
                is Outcome.Retry -> {
                    if (length > before) failures = 0
                    val wait = transferRetryDelayMs(++failures, outcome.retryAfterMs)
                        ?: return NativeEvent.Failed(outcome.kind, outcome.detail)
                    note("retry $failures in ${wait}ms: ${outcome.kind.name} (${outcome.detail})")
                    sleep(wait)
                }
            }
        }
    }

    private fun truncate(file: RandomAccessFile) {
        file.setLength(0)
        length = 0
        etag = null
        lastModified = null
        emit(NativeEvent.Restarted)
    }

    /** One request and its redirect hops, then its body (`_attempt`). */
    private suspend fun attempt(file: RandomAccessFile): Outcome {
        if (length > 0 && ifRange == null) truncate(file)
        val resuming = length > 0
        val sentIfRange = if (resuming) ifRange else null
        var url = spec.url
        var hop = 0
        while (true) {
            coroutineContext.ensureActive()
            val decision = try {
                policy.check(spec, url)
            } catch (e: IOException) {
                coroutineContext.ensureActive()
                note("hop $hop to ${url.host}: name lookup failed (${TransferLog.describe(e)})")
                return Outcome.Retry(FailureKind.network, "name lookup failed (${e.javaClass.simpleName})")
            }
            coroutineContext.ensureActive()
            val allowed = when (decision) {
                is HopDecision.Refused -> {
                    note("hop $hop to ${url.host}: refused, ${decision.reason}")
                    return Outcome.Fatal(FailureKind.unsafeLink, decision.reason)
                }
                is HopDecision.Allowed -> decision
            }
            note(
                "hop $hop to ${allowed.target.host}: allowed, " +
                    allowed.addresses.joinToString(",") { if (it is java.net.Inet6Address) "IPv6" else "IPv4" },
            )
            val headers = ArrayList<Pair<String, String>>()
            // Descriptor headers go only to the origin of the descriptor's
            // own URL (Dart: `_sameOrigin(url, request.url)`).
            if (UrlRules.sameOrigin(url, spec.url)) {
                for ((k, v) in spec.headers) headers.add(k to v)
            }
            headers.add("Accept-Encoding" to "identity")
            if (resuming) {
                headers.add("Range" to "bytes=$length-")
                headers.add("If-Range" to sentIfRange!!)
            }
            val head = RequestHead(allowed.target.host, allowed.target.requestTarget, headers)
            when (val step = hop(file, allowed, head, resuming)) {
                is HopStep.Done -> return step.outcome
                is HopStep.Redirect -> {
                    if (hop >= NativeTransferLimits.MAX_TRANSFER_REDIRECTS) {
                        return Outcome.Fatal(FailureKind.unknown, "too many redirects")
                    }
                    url = UrlRules.resolve(url, step.location) ?: run {
                        note("hop $hop: redirect location unreadable")
                        return Outcome.Fatal(FailureKind.unknown, "bad redirect")
                    }
                    note("hop $hop: redirect to ${url.host}")
                    hop++
                }
            }
        }
    }

    private sealed class HopStep {
        data class Done(val outcome: Outcome) : HopStep()
        data class Redirect(val location: String) : HopStep()
    }

    /**
     * One connection: the request, then a redirect or the body. A cancel
     * (pause or cancel from Dart, or the system stopping the work) closes
     * the socket from a watchdog, so a blocked connect, handshake or read
     * ends at once.
     */
    private suspend fun hop(
        file: RandomAccessFile,
        allowed: HopDecision.Allowed,
        head: RequestHead,
        resuming: Boolean,
    ): HopStep = coroutineScope {
        val closer = Closer()
        val watchdog = launch(Dispatchers.IO, start = CoroutineStart.UNDISPATCHED) {
            try {
                awaitCancellation()
            } finally {
                closer.close()
            }
        }
        try {
            val response = try {
                transport.exchange(allowed.target.host, allowed.addresses, head, closer::set)
            } catch (e: SSLException) {
                coroutineContext.ensureActive()
                note("TLS to ${allowed.target.host} failed: ${TransferLog.describe(e)}")
                // A certificate the platform does not trust for the host is
                // a policy refusal (Dart: TlsException); a connection lost
                // during the handshake is a network error, retried.
                return@coroutineScope HopStep.Done(
                    if (isTrustFailure(e)) {
                        Outcome.Fatal(FailureKind.unsafeLink, "secure connection failed (${e.javaClass.simpleName})")
                    } else {
                        Outcome.Retry(FailureKind.network, "secure connection dropped (${e.javaClass.simpleName})")
                    },
                )
            } catch (e: IOException) {
                // Also a response that is not HTTP/1.1 we accept
                // ([ProtocolException]): Dart's HttpClient fails those with
                // an HttpException, an IOException it retries.
                coroutineContext.ensureActive()
                note("connection to ${allowed.target.host} failed: ${TransferLog.describe(e)}")
                return@coroutineScope HopStep.Done(
                    Outcome.Retry(FailureKind.network, "connection failed (${e.javaClass.simpleName})"),
                )
            }
            note("${allowed.target.host} answered HTTP ${response.status}")
            closer.set(response)
            response.use {
                coroutineContext.ensureActive()
                if (response.status in REDIRECTS) {
                    val location = response.headers.value("location")
                        ?: return@coroutineScope HopStep.Done(
                            Outcome.Fatal(FailureKind.unknown, "redirect without a location"),
                        )
                    HopStep.Redirect(location)
                } else {
                    HopStep.Done(receive(file, response, resuming))
                }
            }
        } finally {
            watchdog.cancel()
        }
    }

    /** Closes what it holds when closed, also what is handed over later. */
    private class Closer {
        private var target: Closeable? = null
        private var closed = false

        @Synchronized
        fun set(c: Closeable) {
            if (closed) quietly(c) else target = c
        }

        @Synchronized
        fun close() {
            closed = true
            target?.let(::quietly)
            target = null
        }

        private fun quietly(c: Closeable) {
            try {
                c.close()
            } catch (e: IOException) {
                // Closing to abort; nothing more to do.
            }
        }
    }

    /** `_receive`. */
    private suspend fun receive(file: RandomAccessFile, response: HttpResponse, resuming: Boolean): Outcome {
        val status = response.status
        val newEtag = response.headers.value("etag")
        val newLastModified = response.headers.value("last-modified")
        when {
            status == 200 -> {
                if (resuming) {
                    if (++restarts > NativeTransferLimits.MAX_TRANSFER_RESTARTS) {
                        return Outcome.Fatal(FailureKind.server, "restarted too often (range ignored)")
                    }
                    truncate(file)
                }
                etag = newEtag
                lastModified = newLastModified
            }
            status == 206 -> {
                if (!resuming) return Outcome.Fatal(FailureKind.unknown, "partial answer to a full request")
                val changed = (etag != null && newEtag != null && newEtag != etag) ||
                    (lastModified != null && newLastModified != null && newLastModified != lastModified)
                val start = contentRangeStart(response.headers.value("content-range"))
                if (changed || start != length) {
                    return Outcome.Restart(if (changed) "validator changed" else "range mismatch")
                }
                etag = newEtag ?: etag
                lastModified = newLastModified ?: lastModified
            }
            status == 416 ->
                return if (resuming) Outcome.Restart("range not satisfiable") else Outcome.Fatal(FailureKind.server, "HTTP 416")
            status == 401 || status == 403 || status == 410 ->
                return Outcome.Fatal(FailureKind.linkRejected, "HTTP $status")
            status == 408 || status == 429 || status == 503 -> {
                val after = if (status == 408) null else retryAfterMs(response.headers.value("retry-after"))
                return Outcome.Retry(FailureKind.server, "HTTP $status", after)
            }
            status in 500..599 -> return Outcome.Retry(FailureKind.server, "HTTP $status")
            status in 400..499 -> return Outcome.Fatal(FailureKind.notFound, "HTTP $status")
            else -> return Outcome.Fatal(FailureKind.unknown, "HTTP $status")
        }
        return body(file, response)
    }

    /** `_body`. */
    private suspend fun body(file: RandomAccessFile, response: HttpResponse): Outcome {
        fun report() = emit(NativeEvent.Progress(length, etag, lastModified))
        val declared = response.contentLength
        if (spec.unknownSize && declared >= 0 && length + declared > spec.limit) {
            return Outcome.Fatal(FailureKind.tooMuchData, "declared $declared bytes, over the ${spec.limit} byte cap")
        }
        val startLength = length
        report()
        var reportedAt = nowMs()
        var reportedBytes = length
        file.seek(length)
        val buffer = ByteArray(64 * 1024)
        try {
            while (true) {
                coroutineContext.ensureActive()
                val n = response.body.read(buffer)
                if (n < 0) break
                if (n == 0) continue
                if (n > spec.limit - length) {
                    return Outcome.Fatal(
                        FailureKind.tooMuchData,
                        "aborted at byte ${spec.limit + 1} of a file declared as ${spec.limit} bytes at most",
                    )
                }
                writeOrStorage(file, buffer, n)
                length += n
                coroutineContext.ensureActive()
                val now = nowMs()
                if (length - reportedBytes >= progressBytes ||
                    now - reportedAt >= NativeTransferLimits.PROGRESS_INTERVAL_MS
                ) {
                    report()
                    reportedAt = now
                    reportedBytes = length
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: StorageWriteException) {
            throw e.cause
        } catch (e: SocketTimeoutException) {
            coroutineContext.ensureActive()
            if (length != reportedBytes) report()
            if (complete()) return Outcome.Finished
            return Outcome.Retry(FailureKind.network, "connection stalled")
        } catch (e: IOException) {
            coroutineContext.ensureActive()
            if (length != reportedBytes) report()
            if (complete()) return Outcome.Finished
            return Outcome.Retry(FailureKind.network, "connection dropped")
        }
        if (length != reportedBytes) report()
        if (spec.unknownSize) {
            if (declared >= 0 && length - startLength != declared) {
                return Outcome.Retry(FailureKind.network, "body ended early")
            }
            return if (length > 0) Outcome.Finished else Outcome.Retry(FailureKind.network, "empty body")
        }
        if (length == spec.expectedBytes) return Outcome.Finished
        return Outcome.Retry(FailureKind.network, "body ended early")
    }

    private class StorageWriteException(override val cause: IOException) : Exception(cause)

    /** A failed write is a disk problem, never a network one. */
    private fun writeOrStorage(file: RandomAccessFile, buffer: ByteArray, n: Int) {
        try {
            file.write(buffer, 0, n)
        } catch (e: IOException) {
            throw StorageWriteException(e)
        }
    }

    private fun complete(): Boolean = !spec.unknownSize && length == spec.expectedBytes

    private fun retryAfterMs(value: String?): Long? {
        val v = value?.trim()
        if (v.isNullOrEmpty()) return null
        v.toLongOrNull()?.let { return if (it < 0) null else it * 1000 }
        return try {
            val format = SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss zzz", Locale.US)
            format.timeZone = TimeZone.getTimeZone("GMT")
            val at = format.parse(v)?.time ?: return null
            val wait = at - nowMs()
            if (wait < 0) 0 else wait
        } catch (e: java.text.ParseException) {
            null
        }
    }

    companion object {
        private val REDIRECTS = setOf(301, 302, 303, 307, 308)
        private val CONTENT_RANGE = Regex("^bytes\\s+(\\d+)-(\\d+)/(\\d+|\\*)$")

        fun contentRangeStart(value: String?): Long? {
            val m = CONTENT_RANGE.matchEntire(value?.trim() ?: "") ?: return null
            return m.groupValues[1].toLongOrNull()
        }

        /** A certificate or host name failure, not a dropped connection. */
        fun isTrustFailure(e: SSLException): Boolean {
            if (e is javax.net.ssl.SSLPeerUnverifiedException) return true
            var t: Throwable? = e
            while (t != null) {
                if (t is java.security.cert.CertificateException) return true
                if (t is java.net.SocketException || t is java.io.EOFException) return false
                t = t.cause
            }
            return e is javax.net.ssl.SSLHandshakeException
        }

        fun isStorageFull(e: Throwable): Boolean {
            var t: Throwable? = e
            while (t != null) {
                val message = t.message ?: ""
                if (storageFullMessages.any { message.contains(it) }) return true
                t = t.cause
            }
            return false
        }
    }
}
