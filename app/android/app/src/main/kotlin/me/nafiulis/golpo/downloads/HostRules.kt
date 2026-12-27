package me.nafiulis.golpo.downloads

/**
 * Host name normalisation and allowlist matching for the native transfer
 * engine (add-search-and-downloads task 3.16), a line-by-line port of
 * golpo_core's `normalizeHostName` (`lib/src/plugins/host_name.dart`),
 * `punycode.dart` and `DomainPattern.matches`
 * (`lib/src/plugins/domain_allowlist.dart`). Both sides are checked against
 * the same vectors (`app/test/platform/downloads/fixtures/
 * transfer_security_vectors.json`, read by `android_engine_test.dart` and by
 * `HostRulesTest`).
 *
 * The one deliberate difference: the Dart allowlist parser also refuses
 * patterns that are public suffixes (`com`, `co.uk`, `*.github.io`), which
 * needs the public suffix list. That list is not ported: patterns reach this
 * engine only from Dart (`DomainAllowlist.patterns`, already validated), and
 * [AllowlistPatterns.parse] re-checks every rule that needs no table (shape,
 * normal form, single-level wildcard, special-use names, no single label).
 */
object HostRules {
    private const val MAX_LABEL_LENGTH = 63
    private const val MAX_NAME_LENGTH = 253

    /** Same set as `specialUseNames` in domain_allowlist.dart. */
    val specialUseNames: Set<String> = setOf(
        "alt", "arpa", "corp", "home", "internal", "intranet", "invalid", "lan",
        "local", "localdomain", "localhost", "onion",
    )

    private val structural = Regex("[\\s/\\\\:@?#%\\[\\]*]")
    private val ldhLabel = Regex("^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$")
    private val numericLastLabel = Regex("^(?:[0-9]+|0x[0-9a-f]*)$")

    /** `_mappedRanges` of host_name.dart. */
    private val mappedRanges: Array<IntArray> = arrayOf(
        intArrayOf(0x00AA, 0x00AA), intArrayOf(0x00BA, 0x00BA), intArrayOf(0x00DF, 0x00DF),
        intArrayOf(0x02B0, 0x02FF), intArrayOf(0x03C2, 0x03C2), intArrayOf(0x1D2C, 0x1DBF),
        intArrayOf(0x200C, 0x200D), intArrayOf(0x2070, 0x209F), intArrayOf(0x2100, 0x214F),
        intArrayOf(0x2150, 0x218F), intArrayOf(0x2460, 0x24FF), intArrayOf(0x2C7C, 0x2C7D),
        intArrayOf(0x2D6F, 0x2D6F), intArrayOf(0x2F00, 0x2FDF), intArrayOf(0x3131, 0x318F),
        intArrayOf(0x3200, 0x33FF), intArrayOf(0xA69C, 0xA69D), intArrayOf(0xA770, 0xA770),
        intArrayOf(0xA7F2, 0xA7F4), intArrayOf(0xA7F8, 0xA7F9), intArrayOf(0xAB5C, 0xAB5F),
        intArrayOf(0xF900, 0xFAFF), intArrayOf(0xFB00, 0xFDFF), intArrayOf(0xFE00, 0xFE0F),
        intArrayOf(0xFE30, 0xFE4F), intArrayOf(0xFE50, 0xFE6F), intArrayOf(0xFE70, 0xFEFF),
        intArrayOf(0xFF00, 0xFFEF), intArrayOf(0x1D400, 0x1D7FF), intArrayOf(0x1E030, 0x1E08F),
        intArrayOf(0x1EE00, 0x1EEFF), intArrayOf(0x1F100, 0x1F1FF), intArrayOf(0x2F800, 0x2FA1F),
        intArrayOf(0xE0000, 0xE0FFF),
    )

    private fun isMapped(c: Int): Boolean = mappedRanges.any { c >= it[0] && c <= it[1] }

    private fun isLdhChar(c: Int): Boolean =
        (c in 0x61..0x7A) || (c in 0x30..0x39) || c == 0x2D

    /** `\p{Ll}\p{Lo}\p{Lm}\p{Mn}\p{Mc}\p{Nd}`. */
    private fun isAllowedUnicode(c: Int): Boolean = when (Character.getType(c)) {
        Character.LOWERCASE_LETTER.toInt(),
        Character.OTHER_LETTER.toInt(),
        Character.MODIFIER_LETTER.toInt(),
        Character.NON_SPACING_MARK.toInt(),
        Character.COMBINING_SPACING_MARK.toInt(),
        Character.DECIMAL_DIGIT_NUMBER.toInt(),
        -> true
        else -> false
    }

    /** `\p{M}`. */
    private fun isMark(c: Int): Boolean = when (Character.getType(c)) {
        Character.NON_SPACING_MARK.toInt(),
        Character.COMBINING_SPACING_MARK.toInt(),
        Character.ENCLOSING_MARK.toInt(),
        -> true
        else -> false
    }

    private fun codePoints(s: String): IntArray = s.codePoints().toArray()

    private fun validULabel(label: String): Boolean {
        val runes = codePoints(label)
        if (runes.isEmpty() || runes.all { it < 0x80 }) return false
        for (c in runes) {
            if (c < 0x80) {
                if (!isLdhChar(c)) return false
            } else {
                if (isMapped(c)) return false
                if (!isAllowedUnicode(c)) return false
            }
        }
        if (isMark(runes.first())) return false
        if (runes.first() == 0x2D || runes.last() == 0x2D) return false
        if (runes.size >= 4 && runes[2] == 0x2D && runes[3] == 0x2D) return false
        return true
    }

    fun toALabel(uLabel: String): String? {
        if (!validULabel(uLabel)) return null
        val encoded = Punycode.encode(uLabel) ?: return null
        val aLabel = "xn--$encoded"
        return if (aLabel.length > MAX_LABEL_LENGTH) null else aLabel
    }

    fun toULabel(aLabel: String): String? {
        if (!aLabel.startsWith("xn--") || aLabel.length > MAX_LABEL_LENGTH) return null
        val body = aLabel.substring(4)
        val unicode = Punycode.decode(body) ?: return null
        if (!validULabel(unicode)) return null
        if (Punycode.encode(unicode) != body) return null
        return unicode
    }

    private fun normalizeLabel(label: String): String? {
        if (label.isEmpty()) return null
        val sb = StringBuilder()
        for (c in codePoints(label)) {
            sb.appendCodePoint(if (c in 0x41..0x5A) c + 0x20 else c)
        }
        val lowered = sb.toString()
        if (lowered.any { it.code >= 0x80 }) return toALabel(lowered)
        if (lowered.length > MAX_LABEL_LENGTH || !ldhLabel.matches(lowered)) return null
        if (lowered.length >= 4 && lowered.substring(2, 4) == "--") {
            return if (toULabel(lowered) == null) null else lowered
        }
        return lowered
    }

    /**
     * Lowercase ASCII with A-labels and no trailing dot, or null: exactly
     * `normalizeHostName` of host_name.dart.
     */
    fun normalizeHostName(host: String): String? {
        if (host.isEmpty() || host.length > MAX_NAME_LENGTH * 4) return null
        if (structural.containsMatchIn(host)) return null
        var name = host
        if (name.endsWith(".")) name = name.substring(0, name.length - 1)
        if (name.isEmpty()) return null
        val out = ArrayList<String>()
        // split keeps empty segments, like Dart's String.split.
        for (label in name.split(".")) {
            out.add(normalizeLabel(label) ?: return null)
        }
        if (numericLastLabel.matches(out.last())) return null
        val result = out.joinToString(".")
        return if (result.length > MAX_NAME_LENGTH) null else result
    }

    /**
     * `isPublicLookingHost` of domain_allowlist.dart: [normalized] has at
     * least two labels and no special-use top label.
     */
    fun isPublicLookingHost(normalized: String): Boolean {
        val labels = normalized.split(".")
        return labels.size >= 2 && labels.last() !in specialUseNames
    }
}

/**
 * One allowlist entry as Dart sends it (`DomainPattern.toString()`).
 * [isAnyHost] is the entry `*` (any public website, plugin API 1.3): [host]
 * is then empty.
 */
class AllowlistPattern private constructor(
    val host: String,
    val isWildcard: Boolean,
    val isAnyHost: Boolean = false,
) {
    /**
     * `DomainPattern.matches`: [normalizedHost] is already normalised (so
     * never an IP address). `*` checks the shape a named entry gives by
     * itself: no single label, no special-use name, no `.test` name.
     */
    fun matches(normalizedHost: String): Boolean {
        if (isAnyHost) {
            return HostRules.isPublicLookingHost(normalizedHost) && !normalizedHost.endsWith(".test")
        }
        if (!isWildcard) return normalizedHost == host
        val suffix = ".$host"
        if (!normalizedHost.endsWith(suffix)) return false
        val label = normalizedHost.substring(0, normalizedHost.length - suffix.length)
        return label.isNotEmpty() && !label.contains('.')
    }

    override fun toString(): String = when {
        isAnyHost -> ANY_HOST
        isWildcard -> "*.$host"
        else -> host
    }

    /** Value equality: two parses of the same text are the same pattern. */
    override fun equals(other: Any?): Boolean =
        other is AllowlistPattern && other.host == host &&
            other.isWildcard == isWildcard && other.isAnyHost == isAnyHost

    override fun hashCode(): Int = toString().hashCode()

    companion object {
        /** `anyHostPermission` in domain_allowlist.dart. */
        const val ANY_HOST = "*"

        /**
         * The pattern [text]: exactly `*`, or a named entry, which must already be in the normal form the
         * Dart allowlist records (lowercase A-labels, `*.` only as the whole
         * first label, at least two labels, no special-use top label). Null
         * for anything else: the engine never repairs a pattern.
         */
        fun parse(text: String): AllowlistPattern? {
            if (text == ANY_HOST) return AllowlistPattern("", isWildcard = false, isAnyHost = true)
            val wildcard = text.startsWith("*.")
            val rest = if (wildcard) text.substring(2) else text
            val normalized = HostRules.normalizeHostName(rest) ?: return null
            if (normalized != rest) return null
            if (!HostRules.isPublicLookingHost(normalized)) return null
            return AllowlistPattern(normalized, wildcard)
        }
    }
}

/** The allowlist of one transfer. */
class Allowlist(val patterns: List<AllowlistPattern>) {
    /** Value equality (SRD-342): without it a loaded spec never equalled the saved one. */
    override fun equals(other: Any?): Boolean = other is Allowlist && other.patterns == patterns

    override fun hashCode(): Int = patterns.hashCode()

    /** `DomainAllowlist.allowsHost`. */
    fun allowsHost(host: String): Boolean {
        val normalized = HostRules.normalizeHostName(host) ?: return false
        return patterns.any { it.matches(normalized) }
    }

    /** The normalised host when allowed, else null. */
    fun checkedHost(host: String): String? {
        val normalized = HostRules.normalizeHostName(host) ?: return null
        return if (patterns.any { it.matches(normalized) }) normalized else null
    }

    /**
     * `DomainAllowlist.namesHost`: an entry other than `*` covers [host].
     * Development hosts need this ([HopPolicy]).
     */
    fun namesHost(host: String): Boolean {
        val normalized = HostRules.normalizeHostName(host) ?: return false
        return patterns.any { !it.isAnyHost && it.matches(normalized) }
    }

    companion object {
        /** Most patterns (`DomainAllowlist.maxPatterns`). */
        const val MAX_PATTERNS = 64

        /** Null when any entry is not a valid, normalised pattern or repeats. */
        fun parse(texts: List<String>): Allowlist? {
            if (texts.size > MAX_PATTERNS) return null
            val out = ArrayList<AllowlistPattern>()
            val seen = HashSet<String>()
            for (t in texts) {
                val p = AllowlistPattern.parse(t) ?: return null
                if (!seen.add(p.toString())) return null
                out.add(p)
            }
            return Allowlist(out)
        }
    }
}

/** RFC 3492, a port of golpo_core's `punycode.dart`. */
object Punycode {
    private const val BASE = 36
    private const val T_MIN = 1
    private const val T_MAX = 26
    private const val SKEW = 38
    private const val DAMP = 700
    private const val INITIAL_BIAS = 72
    private const val INITIAL_N = 0x80
    private const val DELIMITER = 0x2D
    private const val MAX_INT = 0x7FFFFFFF

    private fun adapt(delta: Int, numPoints: Int, firstTime: Boolean): Int {
        var d = if (firstTime) delta / DAMP else delta shr 1
        d += d / numPoints
        var k = 0
        while (d > ((BASE - T_MIN) * T_MAX) shr 1) {
            d /= BASE - T_MIN
            k += BASE
        }
        return k + (BASE - T_MIN + 1) * d / (d + SKEW)
    }

    private fun digitToChar(d: Int): Int = if (d < 26) 0x61 + d else 0x30 + d - 26

    private fun charToDigit(c: Int): Int? = when (c) {
        in 0x30..0x39 -> c - 0x30 + 26
        in 0x41..0x5A -> c - 0x41
        in 0x61..0x7A -> c - 0x61
        else -> null
    }

    private fun isScalar(c: Int): Boolean = c in 0..0x10FFFF && (c < 0xD800 || c > 0xDFFF)

    private fun threshold(k: Int, bias: Int): Int = when {
        k <= bias -> T_MIN
        k >= bias + T_MAX -> T_MAX
        else -> k - bias
    }

    fun encode(input: String): String? {
        // Unpaired surrogates come out of codePoints() as themselves.
        val cps = input.codePoints().toArray()
        if (!cps.all(::isScalar)) return null
        val out = StringBuilder()
        for (c in cps) if (c < 0x80) out.appendCodePoint(c)
        val basicCount = out.length
        var handled = basicCount
        if (basicCount > 0) out.appendCodePoint(DELIMITER)
        var n = INITIAL_N
        var delta = 0L
        var bias = INITIAL_BIAS
        while (handled < cps.size) {
            var m = MAX_INT
            for (c in cps) if (c >= n && c < m) m = c
            if ((m - n).toLong() > (MAX_INT - delta) / (handled + 1)) return null
            delta += (m - n).toLong() * (handled + 1)
            n = m
            for (c in cps) {
                if (c < n) {
                    if (++delta > MAX_INT) return null
                }
                if (c == n) {
                    var q = delta.toInt()
                    var k = BASE
                    while (true) {
                        val t = threshold(k, bias)
                        if (q < t) break
                        out.appendCodePoint(digitToChar(t + (q - t) % (BASE - t)))
                        q = (q - t) / (BASE - t)
                        k += BASE
                    }
                    out.appendCodePoint(digitToChar(q))
                    bias = adapt(delta.toInt(), handled + 1, handled == basicCount)
                    delta = 0
                    handled++
                }
            }
            delta++
            n++
        }
        return out.toString()
    }

    fun decode(input: String): String? {
        if (input.any { it.code >= 0x80 }) return null
        val units = input.map { it.code }
        val b = units.lastIndexOf(DELIMITER)
        val out = ArrayList<Int>()
        if (b > 0) out.addAll(units.subList(0, b))
        var n = INITIAL_N
        var i = 0
        var bias = INITIAL_BIAS
        var pos = if (b > 0) b + 1 else 0
        while (pos < units.size) {
            val oldI = i
            var w = 1
            var k = BASE
            while (true) {
                if (pos >= units.size) return null
                val digit = charToDigit(units[pos++]) ?: return null
                if (digit > (MAX_INT - i) / w) return null
                i += digit * w
                val t = threshold(k, bias)
                if (digit < t) break
                if (w > MAX_INT / (BASE - t)) return null
                w *= BASE - t
                k += BASE
            }
            val length = out.size + 1
            bias = adapt(i - oldI, length, oldI == 0)
            if (i / length > MAX_INT - n) return null
            n += i / length
            i %= length
            if (!isScalar(n) || n < INITIAL_N) return null
            out.add(i, n)
            i++
        }
        val sb = StringBuilder()
        for (c in out) sb.appendCodePoint(c)
        return sb.toString()
    }
}
