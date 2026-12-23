package me.nafiulis.golpo.downloads

import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress

/**
 * Which resolved addresses a transfer may connect to: a port of golpo_core's
 * `classifyAddress` (`lib/src/net/address_policy.dart`), on the address
 * bytes only, never on text. IPv4 is checked against every special-purpose
 * block that is not globally reachable; IPv6 is fail-closed (only global
 * unicast `2000::/3` can be public), and the forms that carry an IPv4
 * address (IPv4-mapped, IPv4-compatible, NAT64 well-known and local-use,
 * 6to4, Teredo) are judged by the embedded address. The names are the Dart
 * enum's, so the shared vectors compare them directly.
 */
enum class AddressCategory {
    public,
    unspecified,
    loopback,
    private,
    sharedAddressSpace,
    linkLocal,
    multicast,
    broadcast,
    documentation,
    benchmarking,
    reserved,
    ;

    val isPublic: Boolean get() = this == public
}

object AddressRules {
    private class Block(val network: Long, val length: Int, val category: AddressCategory)

    /** `_v4Blocks`, in the same order (most specific first where they nest). */
    private val v4Blocks = listOf(
        Block(0x00000000, 8, AddressCategory.unspecified),
        Block(0x0A000000, 8, AddressCategory.private),
        Block(0x64400000, 10, AddressCategory.sharedAddressSpace),
        Block(0x7F000000, 8, AddressCategory.loopback),
        Block(0xA9FE0000, 16, AddressCategory.linkLocal),
        Block(0xAC100000, 12, AddressCategory.private),
        Block(0xC0000200, 24, AddressCategory.documentation),
        Block(0xC0000000, 24, AddressCategory.reserved),
        Block(0xC0586300, 24, AddressCategory.reserved),
        Block(0xC0A80000, 16, AddressCategory.private),
        Block(0xC6120000, 15, AddressCategory.benchmarking),
        Block(0xC6336400, 24, AddressCategory.documentation),
        Block(0xCB007100, 24, AddressCategory.documentation),
        Block(0xE0000000, 4, AddressCategory.multicast),
        Block(0xFFFFFFFF, 32, AddressCategory.broadcast),
        Block(0xF0000000, 4, AddressCategory.reserved),
    )

    fun classify(address: InetAddress): AddressCategory {
        val raw = address.address
        return when {
            address is Inet4Address && raw.size == 4 -> classifyBytes(raw)
            address is Inet6Address && raw.size == 16 -> classifyBytes(raw)
            else -> AddressCategory.reserved
        }
    }

    /** By length: 4 bytes IPv4, 16 bytes IPv6, anything else reserved. */
    fun classifyBytes(raw: ByteArray): AddressCategory {
        val b = IntArray(raw.size) { raw[it].toInt() and 0xFF }
        return when (b.size) {
            4 -> v4(b, 0)
            16 -> v6(b)
            else -> AddressCategory.reserved
        }
    }

    private fun v4(b: IntArray, offset: Int): AddressCategory {
        val v = (b[offset].toLong() shl 24) or (b[offset + 1].toLong() shl 16) or
            (b[offset + 2].toLong() shl 8) or b[offset + 3].toLong()
        for (block in v4Blocks) {
            val mask = (0xFFFFFFFFL shl (32 - block.length)) and 0xFFFFFFFFL
            if (v and mask == block.network) return block.category
        }
        return AddressCategory.public
    }

    private fun v4Of(b: IntArray, i0: Int, i1: Int, i2: Int, i3: Int): AddressCategory =
        v4(intArrayOf(b[i0], b[i1], b[i2], b[i3]), 0)

    private fun zero(b: IntArray, from: Int, to: Int): Boolean {
        for (i in from until to) if (b[i] != 0) return false
        return true
    }

    private fun worst(categories: List<AddressCategory>): AddressCategory =
        categories.firstOrNull { !it.isPublic } ?: AddressCategory.public

    private fun v6(b: IntArray): AddressCategory {
        if (zero(b, 0, 15)) {
            if (b[15] == 0) return AddressCategory.unspecified
            if (b[15] == 1) return AddressCategory.loopback
        }
        if (zero(b, 0, 10) &&
            ((b[10] == 0 && b[11] == 0) || (b[10] == 0xFF && b[11] == 0xFF))
        ) {
            return v4(b, 12)
        }
        val w0 = (b[0] shl 8) or b[1]
        val w1 = (b[2] shl 8) or b[3]
        val w2 = (b[4] shl 8) or b[5]
        if (w0 == 0x0064 && w1 == 0xFF9B && zero(b, 4, 12)) return v4(b, 12)
        if (w0 == 0x0064 && w1 == 0xFF9B && w2 == 0x0001) {
            val layouts = listOf(
                v4Of(b, 6, 7, 9, 10),
                v4Of(b, 7, 9, 10, 11),
                v4Of(b, 9, 10, 11, 12),
                v4Of(b, 12, 13, 14, 15),
            ).filter { it != AddressCategory.unspecified }
            return if (layouts.isEmpty()) AddressCategory.unspecified else worst(layouts)
        }
        if (b[0] == 0xFF) return AddressCategory.multicast
        if (b[0] == 0xFE && (b[1] and 0xC0) == 0x80) return AddressCategory.linkLocal
        if (b[0] == 0xFE && (b[1] and 0xC0) == 0xC0) return AddressCategory.private
        if ((b[0] and 0xFE) == 0xFC) return AddressCategory.private
        if ((b[0] and 0xE0) != 0x20) return AddressCategory.reserved
        if (w0 == 0x2001 && w1 == 0x0DB8) return AddressCategory.documentation
        if (w0 == 0x3FFF && (w1 and 0xF000) == 0x0000) return AddressCategory.documentation
        if (w0 == 0x2001 && w1 == 0x0002 && w2 == 0x0000) return AddressCategory.benchmarking
        if (w0 == 0x2001 && (w1 and 0xFFF0) == 0x0010) return AddressCategory.reserved
        if (w0 == 0x2001 && (w1 and 0xFFF0) == 0x0020) return AddressCategory.reserved
        if (w0 == 0x2002) return v4(b, 2)
        if (w0 == 0x2001 && w1 == 0x0000) {
            val client = IntArray(4) { b[12 + it] xor 0xFF }
            return worst(listOf(v4(b, 4), v4(client, 0)))
        }
        return AddressCategory.public
    }
}
