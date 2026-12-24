package me.nafiulis.golpo.downloads

import android.content.Context
import android.content.pm.ApplicationInfo
import java.net.Inet4Address
import java.net.InetAddress

/**
 * DEBUG SOURCE SET ONLY: the development hosts of the native download
 * engine (add-reference-plugins design D9 point 2; task 4.19). The release
 * and profile source sets hold a `DevHostExemptions` that accepts nothing,
 * so this file and [DEV_HOSTS_MARKER] are never compiled into those builds.
 *
 * Dart sends `devHostNames` (the fixed list of `golpo_plugin_host`) and
 * `devHostAddress` (the configured loopback or private address) in a
 * `start` map only when the app was built with `GOLPO_DEV_HOSTS`
 * (`app/lib/platform/downloads/dev_hosts_channel.dart`). They are used
 * only when the running app is debuggable (defence in depth: a debug
 * source set never ships, and `FLAG_DEBUGGABLE` is checked as well); a
 * missing, malformed or out-of-range value means no exemption (fail
 * closed), never a refused transfer.
 *
 * What it allows is narrow: a resolved address that is not public passes
 * only for a listed name AND only if it is exactly the configured address.
 * A listed name at any other non-public address, and an unlisted name at
 * the configured address, are refused as before; HTTPS, port 443, the
 * allowlist and per-hop redirect checks are unchanged.
 */
object DevHostExemptions {
    const val NAMES_KEY = "devHostNames"
    const val ADDRESS_KEY = "devHostAddress"

    /** More names than the fixed list could ever hold: not ours. */
    const val MAX_NAMES = 16

    private val dottedQuad = Regex("^(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})$")

    /** Whether the running app is debuggable (the only builds that may use them). */
    fun allowedIn(context: Context): Boolean =
        (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    /**
     * The exemption [args] carry, or null: always null unless [allowed]; null
     * when either key is missing, a name is not a host name in normal form,
     * or the address is not an IPv4 loopback or private literal (IPv6 is not
     * accepted here: the emulator's host is `10.0.2.2`).
     */
    fun parse(args: Map<*, *>, allowed: Boolean): AddressExemption? {
        if (!allowed) return null
        val rawNames = args[NAMES_KEY] as? List<*> ?: return null
        val rawAddress = args[ADDRESS_KEY] as? String ?: return null
        if (rawNames.isEmpty() || rawNames.size > MAX_NAMES) return null
        val names = LinkedHashSet<String>()
        for (n in rawNames) {
            val name = n as? String ?: return null
            if (HostRules.normalizeHostName(name) != name) return null
            names.add(name)
        }
        val address = parseIPv4(rawAddress) ?: return null
        val category = AddressRules.classify(address)
        if (category != AddressCategory.loopback && category != AddressCategory.private) return null
        return DevHostExemption(names, address)
    }

    /** A dotted-quad literal to its address, without any name lookup. */
    private fun parseIPv4(text: String): Inet4Address? {
        val m = dottedQuad.matchEntire(text) ?: return null
        val bytes = ByteArray(4)
        for (i in 0 until 4) {
            val v = m.groupValues[i + 1].toInt()
            if (v > 255) return null
            bytes[i] = v.toByte()
        }
        return InetAddress.getByAddress(bytes) as? Inet4Address
    }
}

/**
 * A string present only in builds that contain this file (debug builds);
 * the release guardrail (task 4.15) can search a release artefact for it.
 * The same value as `devHostsMarker` in `golpo_plugin_host`.
 */
const val DEV_HOSTS_MARKER = "golpo-dev-hosts-enabled-d9-4f2c81"

/** See [DevHostExemptions]. */
data class DevHostExemption(val names: Set<String>, val address: Inet4Address) : AddressExemption {
    override fun exempts(host: String, address: InetAddress): Boolean =
        lists(host) && address is Inet4Address && address.address.contentEquals(this.address.address)

    override fun lists(host: String): Boolean = host in names

    override fun refusal(category: AddressCategory): String =
        "$DEV_HOSTS_MARKER: a development name resolved to a ${category.name} address " +
            "that is not the configured development address"

    override fun toMap(): Map<String, Any?> = mapOf(
        DevHostExemptions.NAMES_KEY to names.sorted(),
        DevHostExemptions.ADDRESS_KEY to address.hostAddress,
    )
}
