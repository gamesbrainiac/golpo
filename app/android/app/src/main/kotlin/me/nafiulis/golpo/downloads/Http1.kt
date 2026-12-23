package me.nafiulis.golpo.downloads

import java.io.BufferedInputStream
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

/** A protocol error in a response: the server spoke something that is not HTTP/1.1 we accept. */
class ProtocolException(message: String) : IOException(message)

/** One request of a hop, written by [Http1.writeRequest]. */
data class RequestHead(
    val host: String,
    val target: String,
    val headers: List<Pair<String, String>>,
)

/** Response headers, case-insensitive, several values per name. */
class ResponseHeaders(private val values: Map<String, List<String>>) {
    /** The single value of [name]; null when absent. Several values are joined like Dart's `value` refuses: we take none. */
    fun value(name: String): String? {
        val list = values[name.lowercase()] ?: return null
        return if (list.size == 1) list[0] else null
    }

    fun all(name: String): List<String> = values[name.lowercase()] ?: emptyList()

    fun has(name: String): Boolean = values.containsKey(name.lowercase())
}

/** A response whose body is read from [body]; closing it closes the connection. */
class HttpResponse(
    val status: Int,
    val headers: ResponseHeaders,
    /** Declared body length, or -1 (chunked or until close), like Dart's `contentLength`. */
    val contentLength: Long,
    val body: InputStream,
    private val connection: Closeable,
) : Closeable {
    override fun close() {
        try {
            connection.close()
        } catch (e: IOException) {
            // Nothing more to do with it.
        }
    }
}

/**
 * The small HTTP/1.1 client half the engine needs, written out so nothing
 * of the platform's HTTP stack (proxies, automatic redirects, caches,
 * cookies, connection pools, its own DNS) can take part. One request per
 * connection (`Connection: close`).
 */
object Http1 {
    private val token = Regex("^[!#$%&'*+\\-.^_`|~0-9A-Za-z]+$")

    fun writeRequest(out: OutputStream, head: RequestHead) {
        val sb = StringBuilder()
        sb.append("GET ").append(head.target).append(" HTTP/1.1\r\n")
        sb.append("Host: ").append(head.host).append("\r\n")
        for ((name, value) in head.headers) {
            // Every name and value was validated before; refuse once more
            // anything that could split the request.
            if (name.any { it == '\r' || it == '\n' } || value.any { it == '\r' || it == '\n' || it == '\u0000' }) {
                throw ProtocolException("header would split the request")
            }
            sb.append(name).append(": ").append(value).append("\r\n")
        }
        sb.append("Connection: close\r\n\r\n")
        if (head.target.any { it.code <= 0x20 || it.code >= 0x7F }) throw ProtocolException("bad request target")
        out.write(sb.toString().toByteArray(Charsets.ISO_8859_1))
        out.flush()
    }

    /** Reads the status line and headers (skipping 1xx answers) and frames the body. */
    fun readResponse(raw: InputStream, connection: Closeable): HttpResponse {
        val input = if (raw is BufferedInputStream) raw else BufferedInputStream(raw, 16 * 1024)
        var total = 0
        while (true) {
            val statusLine = readLine(input)
            total += statusLine.length
            val m = Regex("^HTTP/1\\.[01] ([0-9]{3})(?: .*)?$").matchEntire(statusLine)
                ?: throw ProtocolException("bad status line")
            val status = m.groupValues[1].toInt()
            val headers = LinkedHashMap<String, MutableList<String>>()
            var count = 0
            while (true) {
                val line = readLine(input)
                total += line.length + 2
                if (total > NativeTransferLimits.MAX_HEADER_BYTES) throw ProtocolException("headers too large")
                if (line.isEmpty()) break
                if (line[0] == ' ' || line[0] == '\t') throw ProtocolException("folded header")
                val colon = line.indexOf(':')
                if (colon <= 0) throw ProtocolException("bad header line")
                val name = line.substring(0, colon)
                if (!token.matches(name)) throw ProtocolException("bad header name")
                if (++count > NativeTransferLimits.MAX_RESPONSE_HEADERS) throw ProtocolException("too many headers")
                headers.getOrPut(name.lowercase()) { ArrayList() }.add(line.substring(colon + 1).trim(' ', '\t'))
            }
            if (status in 100..199) {
                if (status == 101) throw ProtocolException("unexpected protocol switch")
                continue
            }
            val h = ResponseHeaders(headers)
            return frame(status, h, input, connection)
        }
    }

    private fun frame(status: Int, h: ResponseHeaders, input: InputStream, connection: Closeable): HttpResponse {
        if (status == 204 || status == 304) {
            return HttpResponse(status, h, 0, LimitedInputStream(input, 0), connection)
        }
        val te = h.all("transfer-encoding").flatMap { it.split(',') }.map { it.trim().lowercase() }.filter { it.isNotEmpty() }
        if (te.isNotEmpty()) {
            if (te.last() != "chunked" || te.dropLast(1).any { it != "identity" }) {
                throw ProtocolException("unsupported transfer coding")
            }
            return HttpResponse(status, h, -1, ChunkedInputStream(input), connection)
        }
        val lengths = h.all("content-length").flatMap { it.split(',') }.map { it.trim() }.toSet()
        if (lengths.isNotEmpty()) {
            if (lengths.size != 1) throw ProtocolException("conflicting content lengths")
            val text = lengths.first()
            if (!Regex("^[0-9]{1,18}$").matches(text)) throw ProtocolException("bad content length")
            val length = text.toLong()
            return HttpResponse(status, h, length, LimitedInputStream(input, length), connection)
        }
        return HttpResponse(status, h, -1, input, connection)
    }

    /** A CRLF (or bare LF) terminated ISO-8859-1 line, at most [NativeTransferLimits.MAX_HEADER_LINE]. */
    fun readLine(input: InputStream): String {
        val sb = StringBuilder()
        while (true) {
            val b = input.read()
            if (b < 0) throw EOFException("connection closed in the headers")
            if (b == '\n'.code) {
                if (sb.isNotEmpty() && sb[sb.length - 1] == '\r') sb.setLength(sb.length - 1)
                return sb.toString()
            }
            if (sb.length >= NativeTransferLimits.MAX_HEADER_LINE) throw ProtocolException("header line too long")
            sb.append(b.toChar())
        }
    }
}

/** Exactly [length] bytes; ending earlier is an [EOFException]. */
class LimitedInputStream(private val input: InputStream, private var remaining: Long) : InputStream() {
    override fun read(): Int {
        val one = ByteArray(1)
        val n = read(one, 0, 1)
        return if (n < 0) -1 else one[0].toInt() and 0xFF
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (remaining <= 0) return -1
        val n = input.read(b, off, minOf(len.toLong(), remaining).toInt())
        if (n < 0) throw EOFException("body ended early")
        remaining -= n
        return n
    }
}

/** RFC 9112 chunked decoding; trailers are read and dropped. */
class ChunkedInputStream(private val input: InputStream) : InputStream() {
    private var remaining = 0L
    private var done = false

    override fun read(): Int {
        val one = ByteArray(1)
        val n = read(one, 0, 1)
        return if (n < 0) -1 else one[0].toInt() and 0xFF
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (done) return -1
        if (remaining == 0L) {
            val line = Http1.readLine(input).substringBefore(';').trim()
            if (!Regex("^[0-9A-Fa-f]{1,15}$").matches(line)) throw ProtocolException("bad chunk size")
            remaining = line.toLong(16)
            if (remaining == 0L) {
                while (Http1.readLine(input).isNotEmpty()) {
                    // Trailer fields are not used.
                }
                done = true
                return -1
            }
        }
        val n = input.read(b, off, minOf(len.toLong(), remaining).toInt())
        if (n < 0) throw EOFException("chunk ended early")
        remaining -= n
        if (remaining == 0L && Http1.readLine(input).isNotEmpty()) throw ProtocolException("bad chunk end")
        return n
    }
}
