package me.nafiulis.golpo.downloads

import java.io.File
import java.net.URI
import java.net.URISyntaxException
import java.util.Locale

/** Limits of the native engine: the values of golpo_core's `DownloadLimits`. */
object NativeTransferLimits {
    const val MAX_FILES = 500
    const val MAX_FILE_BYTES = 4294967296L
    const val MAX_UNKNOWN_SIZE_BYTES = 104857600L
    const val MAX_ENTRY_ID_LENGTH = 64
    const val MAX_TOTAL_BYTES = 21474836480L
    const val STORAGE_MARGIN_PERCENT = 10L
    const val MAX_TRANSFER_RETRIES = 5
    const val TRANSFER_RETRY_BASE_MS = 2_000L
    const val TRANSFER_RETRY_MAX_DELAY_MS = 60_000L
    const val MAX_RETRY_AFTER_MS = 5L * 60 * 1000
    const val MAX_TRANSFER_RESTARTS = 3
    const val MAX_TRANSFER_REDIRECTS = 5
    const val CONNECT_TIMEOUT_MS = 30_000
    const val DNS_TIMEOUT_MS = 10_000L
    const val MAX_RESOLVED_ADDRESSES = 16
    const val HTTPS_PORT = 443
    const val IDLE_TIMEOUT_MS = 60_000
    const val PROGRESS_BYTES = 4L * 1024 * 1024
    const val PROGRESS_INTERVAL_MS = 500L

    // Contract limits (`ContractLimits`) re-checked on what Dart sends.
    const val URL_MAX_LENGTH = 2048
    const val MAX_HEADERS = 16
    const val HEADER_NAME_MAX_LENGTH = 64
    const val HEADER_VALUE_MAX_LENGTH = 4096
    const val VALIDATOR_MAX_LENGTH = 1024
    const val TITLE_MAX_LENGTH = 200

    // Response parsing (this engine's own bounds).
    const val MAX_HEADER_LINE = 16 * 1024
    const val MAX_RESPONSE_HEADERS = 128
    const val MAX_HEADER_BYTES = 64 * 1024
}

/** Thrown for anything Dart sent that the engine will not accept. */
class InvalidTransferSpec(message: String) : Exception(message)

/**
 * Where part files may live: `<filesDir>/Downloads/<entryId>/<ordinal>.part`
 * and nowhere else (the same layout as golpo_core's `DownloadPaths`, under
 * the storage root path_provider gives Dart on Android, `Context.filesDir`).
 * The engine derives every path itself from the entry id and ordinal; the
 * path Dart sends must be exactly that path or the transfer is refused.
 */
class StagingDirectory(root: File) {
    val root: File = root.canonicalFile

    fun partFile(entryId: String, ordinal: Int): File {
        if (!SAFE_SEGMENT.matches(entryId)) throw InvalidTransferSpec("entry id is not a host-generated id")
        if (ordinal < 0 || ordinal >= NativeTransferLimits.MAX_FILES) throw InvalidTransferSpec("ordinal out of range")
        val file = File(File(root, entryId), "$ordinal.part")
        val canonical = file.canonicalFile
        if (!contains(canonical) || canonical.path != file.path) {
            throw InvalidTransferSpec("part file outside the downloads directory")
        }
        return canonical
    }

    /** Whether [file] (canonical) lies strictly inside [root]. */
    fun contains(file: File): Boolean = file.path.startsWith(root.path + File.separator)

    /**
     * [claimed] must name the same file as [partFile] of [entryId] and
     * [ordinal]: absolute, ending in `<entryId>/<ordinal>.part`, no `.` or
     * `..` segment, and the same canonical file. The root may be spelled
     * differently: Android's `filesDir` is `/data/user/0/<pkg>/files`, a
     * symlink to `/data/data/<pkg>/files` (SRD-316 device defect: comparing
     * the spellings refused every transfer on the tablet).
     */
    fun checkClaimed(claimed: String, entryId: String, ordinal: Int): File {
        val expected = partFile(entryId, ordinal)
        val given = File(claimed)
        if (!given.isAbsolute) throw InvalidTransferSpec("part file path is not absolute")
        val segments = claimed.split('/')
        if (segments.any { it == "." || it == ".." }) throw InvalidTransferSpec("part file path has dot segments")
        if (given.name != "$ordinal.part" || given.parentFile?.name != entryId) {
            throw InvalidTransferSpec("part file is not the engine's own path")
        }
        if (given.canonicalFile.path != expected.path) {
            throw InvalidTransferSpec("part file is outside the downloads directory")
        }
        return expected
    }

    companion object {
        val SAFE_SEGMENT = Regex("^[A-Za-z0-9_-]{1,${NativeTransferLimits.MAX_ENTRY_ID_LENGTH}}$")
    }
}

/** A URL that passed [UrlRules.check]: connect to [host] only. */
data class CheckedTarget(val uri: URI, val host: String) {
    /** The request target (`/path?query`), never empty. */
    val requestTarget: String
        get() {
            val path = uri.rawPath.let { if (it.isNullOrEmpty()) "/" else it }
            val query = uri.rawQuery
            return if (query == null) path else "$path?$query"
        }
}

/** The outcome of one URL check. */
sealed class UrlDecision {
    data class Allowed(val target: CheckedTarget) : UrlDecision()
    data class Refused(val reason: String) : UrlDecision()
}

/**
 * The URL half of the per-hop policy, the native twin of
 * `SecureTransferPolicy.urlRefusal` plus `DomainAllowlist.checkedUri`:
 * `https`, an authority, no userinfo, the default port, not an IP literal,
 * the host on the allowlist after normalisation.
 *
 * Fail-closed differences from Dart (vectors marked in the fixture): URL
 * text with a backslash, whitespace or a control character is refused (as
 * `DomainAllowlist.allowsUrl` does for text); a host that is not plain
 * ASCII or is percent-encoded is refused (`java.net.URI` reads such an
 * authority as registry-based and gives no host), where Dart decodes it.
 */
object UrlRules {
    private val ambiguousText = Regex("[\\\\\\s\\x00-\\x1F\\x7F]")
    private val numericLabel = Regex("^(?:[0-9]+|0x[0-9a-f]*)$")

    fun parse(text: String): URI? {
        if (text.length > NativeTransferLimits.URL_MAX_LENGTH * 2) return null
        if (ambiguousText.containsMatchIn(text)) return null
        return try {
            URI(encodeIllegal(text))
        } catch (e: URISyntaxException) {
            null
        }
    }

    /**
     * Percent-encodes (UTF-8) the characters `java.net.URI` refuses but URL
     * parsers (Dart's `Uri`, browsers) encode for you: non-ASCII and
     * `"<>^`{|}`. A server's `Location` with such a character in its path
     * would otherwise end the transfer as "bad redirect". Whitespace,
     * controls and backslashes never get here ([ambiguousText]). A host
     * that needed encoding gets no host from `URI` and is refused.
     */
    private fun encodeIllegal(text: String): String {
        val sb = StringBuilder()
        for (cp in text.codePoints().toArray()) {
            if (cp < 0x80 && cp.toChar() !in "\"<>^`{|}") {
                sb.append(cp.toChar())
            } else {
                for (b in String(Character.toChars(cp)).toByteArray(Charsets.UTF_8)) {
                    sb.append('%').append(String.format(Locale.ROOT, "%02X", b.toInt() and 0xFF))
                }
            }
        }
        return sb.toString()
    }

    fun check(uri: URI, allowlist: Allowlist): UrlDecision {
        if (uri.scheme == null || uri.scheme.lowercase() != "https") return UrlDecision.Refused("not an https link")
        if (uri.rawAuthority == null) return UrlDecision.Refused("not an https link")
        if (uri.rawUserInfo != null) return UrlDecision.Refused("a link with credentials")
        if (uri.port != -1 && uri.port != NativeTransferLimits.HTTPS_PORT) {
            return UrlDecision.Refused("a link to a non-default port")
        }
        val host = uri.host ?: return UrlDecision.Refused("a host not on the plugin's allowlist")
        if (host.startsWith("[") || host.contains(':') || looksLikeIpv4(host)) {
            return UrlDecision.Refused("a link to an address instead of a host name")
        }
        // A registry-based authority (anything after the host but the port)
        // never gets here: URI.host is null for it.
        val checked = allowlist.checkedHost(host)
            ?: return UrlDecision.Refused("a host not on the plugin's allowlist")
        return UrlDecision.Allowed(CheckedTarget(uri, checked))
    }

    /** `looksLikeIpLiteral` for the IPv4 side: the last label numeric. */
    private fun looksLikeIpv4(host: String): Boolean {
        var t = host.lowercase()
        if (t.endsWith(".")) t = t.substring(0, t.length - 1)
        if (t.isEmpty()) return false
        return numericLabel.matches(t.substringAfterLast('.'))
    }

    /** The redirect target [location] resolved against [base], or null. */
    fun resolve(base: URI, location: String): URI? {
        val ref = parse(location) ?: return null
        return try {
            base.resolve(ref)
        } catch (e: IllegalArgumentException) {
            null
        }
    }

    /** Same scheme, host (any case) and port: where descriptor headers may go. */
    fun sameOrigin(a: URI, b: URI): Boolean =
        a.scheme.equals(b.scheme, ignoreCase = true) &&
            (a.host ?: "").equals(b.host ?: "", ignoreCase = true) &&
            effectivePort(a) == effectivePort(b)

    private fun effectivePort(u: URI): Int = if (u.port == -1) NativeTransferLimits.HTTPS_PORT else u.port
}

/** Header rules of the plugin contract (`readDownloadHeaders`), re-checked. */
object HeaderRules {
    private val token = Regex("^[!#$%&'*+\\-.^_`|~0-9A-Za-z]+$")
    private val value = Regex("^[\\x21-\\x7E](?:[\\x20-\\x7E]*[\\x21-\\x7E])?$")
    private val validator = Regex("^[\\x20-\\x7E]+$")

    /** `forbiddenDownloadHeaders`. */
    val forbidden: Set<String> = setOf(
        "accept-encoding", "connection", "content-length", "expect", "host",
        "http2-settings", "if-match", "if-modified-since", "if-none-match",
        "if-range", "if-unmodified-since", "keep-alive", "range", "te", "trailer",
        "transfer-encoding", "upgrade",
    )

    fun check(headers: Map<String, String>): Map<String, String> {
        if (headers.size > NativeTransferLimits.MAX_HEADERS) throw InvalidTransferSpec("too many headers")
        val out = LinkedHashMap<String, String>()
        for ((name, v) in headers) {
            if (name.isEmpty() || name.length > NativeTransferLimits.HEADER_NAME_MAX_LENGTH || !token.matches(name)) {
                throw InvalidTransferSpec("bad header name")
            }
            val lower = name.lowercase()
            if (lower in forbidden || lower.startsWith("proxy-")) throw InvalidTransferSpec("forbidden header")
            if (v.isEmpty() || v.length > NativeTransferLimits.HEADER_VALUE_MAX_LENGTH || !value.matches(v)) {
                throw InvalidTransferSpec("bad header value")
            }
            if (out.put(lower, v) != null) throw InvalidTransferSpec("duplicate header")
        }
        return out
    }

    /** An `ETag` or `Last-Modified` value safe to send back in `If-Range`. */
    fun checkValidator(v: String?): String? {
        if (v == null) return null
        if (v.length > NativeTransferLimits.VALIDATOR_MAX_LENGTH || !validator.matches(v)) {
            throw InvalidTransferSpec("bad validator")
        }
        return v
    }
}

/**
 * One transfer as Dart asked for it, validated. The id is
 * `<entryId>/<ordinal>` (`TransferRequest.id`).
 */
data class TransferSpec(
    val entryId: String,
    val ordinal: Int,
    val url: URI,
    val partFile: File,
    val expectedBytes: Long,
    val maxBytesWhenUnknown: Long?,
    val headers: Map<String, String>,
    val etag: String?,
    val lastModified: String?,
    val allowlist: Allowlist,
    val title: String,
    val unmeteredOnly: Boolean,
    /**
     * Development builds only (add-reference-plugins task 4.19): the
     * exemption [HopPolicy] applies to the development names. Always null
     * in release and profile builds ([DevHostExemptions] of their source
     * sets) and in a build that is not debuggable.
     */
    val devHosts: AddressExemption? = null,
    /** The bytes of all files of the entry, and of those before this one; both 0 when not told. */
    val entryBytes: Long = 0,
    val bytesBefore: Long = 0,
) {
    val id: String get() = "$entryId/$ordinal"

    /** Whether the size is unknown AND Dart allowed that. */
    val unknownSize: Boolean get() = expectedBytes == 0L && maxBytesWhenUnknown != null

    /** The most bytes this transfer may write. */
    val limit: Long get() = if (unknownSize) maxBytesWhenUnknown!! else expectedBytes

    /** Names (never values) of the fields that differ from [other]; empty when equal. */
    fun differingFields(other: TransferSpec?): List<String> {
        if (other == null) return listOf("missing")
        return buildList {
            if (entryId != other.entryId) add("entryId")
            if (ordinal != other.ordinal) add("ordinal")
            if (url != other.url) add("url")
            if (partFile != other.partFile) add("partFile")
            if (expectedBytes != other.expectedBytes) add("expectedBytes")
            if (maxBytesWhenUnknown != other.maxBytesWhenUnknown) add("maxBytesWhenUnknown")
            if (headers != other.headers) add("headers")
            if (etag != other.etag) add("etag")
            if (lastModified != other.lastModified) add("lastModified")
            if (allowlist != other.allowlist) add("allowlist")
            if (title != other.title) add("title")
            if (unmeteredOnly != other.unmeteredOnly) add("unmeteredOnly")
            if (devHosts != other.devHosts) add("devHosts")
            if (entryBytes != other.entryBytes) add("entryBytes")
            if (bytesBefore != other.bytesBefore) add("bytesBefore")
        }
    }

    /** Back to the map [parse] reads (persisted encrypted, never in plain). */
    fun toMap(): Map<String, Any?> = mapOf(
        "entryId" to entryId,
        "ordinal" to ordinal,
        "url" to url.toString(),
        "partFile" to partFile.path,
        "expectedBytes" to expectedBytes,
        "maxBytesWhenUnknown" to maxBytesWhenUnknown,
        "headers" to headers,
        "etag" to etag,
        "lastModified" to lastModified,
        "allowlist" to allowlist.patterns.map { it.toString() },
        "title" to title,
        "unmeteredOnly" to unmeteredOnly,
        "entryBytes" to entryBytes,
        "bytesBefore" to bytesBefore,
    ) + (devHosts?.toMap() ?: emptyMap())

    companion object {
        /**
         * Validates everything in [args] (the `start` call's map). Refuses
         * with [InvalidTransferSpec] on a missing or mistyped field, a path
         * that is not the engine's own, bad headers or validators, sizes
         * outside the limits, or an allowlist that is not in normal form.
         * The URL itself is checked per hop by the transfer (a refusal there
         * is a policy failure, not invalid input).
         *
         * The development names and address are read only when
         * [devHostsAllowed] (the running app is debuggable) and only by the
         * debug source set's [DevHostExemptions]; otherwise they are ignored.
         */
        fun parse(args: Map<*, *>, staging: StagingDirectory, devHostsAllowed: Boolean = false): TransferSpec {
            val entryId = args["entryId"] as? String ?: throw InvalidTransferSpec("entryId missing")
            val ordinal = (args["ordinal"] as? Number)?.toLong()
                ?: throw InvalidTransferSpec("ordinal missing")
            if (ordinal < 0 || ordinal >= NativeTransferLimits.MAX_FILES) throw InvalidTransferSpec("ordinal out of range")
            val id = args["id"] as? String
            if (id != null && id != "$entryId/$ordinal") throw InvalidTransferSpec("id does not match")
            val urlText = args["url"] as? String ?: throw InvalidTransferSpec("url missing")
            if (urlText.length > NativeTransferLimits.URL_MAX_LENGTH) throw InvalidTransferSpec("url too long")
            val url = UrlRules.parse(urlText) ?: throw InvalidTransferSpec("url unreadable")
            val claimed = args["partFile"] as? String ?: throw InvalidTransferSpec("partFile missing")
            val part = staging.checkClaimed(claimed, entryId, ordinal.toInt())
            val expected = (args["expectedBytes"] as? Number)?.toLong()
                ?: throw InvalidTransferSpec("expectedBytes missing")
            if (expected < 0 || expected > NativeTransferLimits.MAX_FILE_BYTES) {
                throw InvalidTransferSpec("expectedBytes out of range")
            }
            val unknownCap = (args["maxBytesWhenUnknown"] as? Number)?.toLong()
            if (unknownCap != null &&
                (expected != 0L || unknownCap <= 0 || unknownCap > NativeTransferLimits.MAX_UNKNOWN_SIZE_BYTES)
            ) {
                throw InvalidTransferSpec("maxBytesWhenUnknown out of range")
            }
            val rawHeaders = args["headers"] as? Map<*, *> ?: emptyMap<String, String>()
            val headers = HeaderRules.check(
                rawHeaders.entries.associate { (k, v) ->
                    (k as? String ?: throw InvalidTransferSpec("bad header")) to
                        (v as? String ?: throw InvalidTransferSpec("bad header"))
                },
            )
            val rawAllowlist = args["allowlist"] as? List<*> ?: throw InvalidTransferSpec("allowlist missing")
            val allowlist = Allowlist.parse(
                rawAllowlist.map { it as? String ?: throw InvalidTransferSpec("bad allowlist entry") },
            ) ?: throw InvalidTransferSpec("allowlist not in normal form")
            val entryBytes = (args["entryBytes"] as? Number)?.toLong() ?: 0
            val bytesBefore = (args["bytesBefore"] as? Number)?.toLong() ?: 0
            if (entryBytes < 0 || entryBytes > NativeTransferLimits.MAX_TOTAL_BYTES ||
                bytesBefore < 0 || (bytesBefore > 0 && bytesBefore + expected > entryBytes)
            ) {
                throw InvalidTransferSpec("entry sizes out of range")
            }
            val title = (args["title"] as? String ?: "").take(NativeTransferLimits.TITLE_MAX_LENGTH)
            return TransferSpec(
                entryId = entryId,
                ordinal = ordinal.toInt(),
                url = url,
                partFile = part,
                expectedBytes = expected,
                maxBytesWhenUnknown = unknownCap,
                headers = headers,
                etag = HeaderRules.checkValidator(args["etag"] as? String),
                lastModified = HeaderRules.checkValidator(args["lastModified"] as? String),
                allowlist = allowlist,
                title = title,
                unmeteredOnly = args["unmeteredOnly"] as? Boolean ?: true,
                devHosts = DevHostExemptions.parse(args, devHostsAllowed),
                entryBytes = entryBytes,
                bytesBefore = bytesBefore,
            )
        }
    }
}
