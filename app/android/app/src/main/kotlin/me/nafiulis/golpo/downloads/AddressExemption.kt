package me.nafiulis.golpo.downloads

import java.net.InetAddress

/**
 * A development-only exception to the public-address rule of [HopPolicy]
 * (add-reference-plugins design D9 point 2; task 4.19). Only
 * `DevHostExemptions.parse` of the DEBUG source set makes one; the release
 * and profile source sets' `DevHostExemptions` never does, so in those
 * builds [TransferSpec.devHosts] is always null and this interface has no
 * implementation at all.
 */
interface AddressExemption {
    /**
     * Whether [address], a resolved address of [host] that is not public,
     * may be used: only for a listed name and only if it is exactly the
     * configured address.
     */
    fun exempts(host: String, address: InetAddress): Boolean

    /** Whether [host] is a listed development name. */
    fun lists(host: String): Boolean

    /** The refusal text when a listed name resolved to another address. */
    fun refusal(category: AddressCategory): String

    /** The `start` map entries `DevHostExemptions.parse` reads back. */
    fun toMap(): Map<String, Any?>
}
