package me.nafiulis.golpo

import java.net.InetAddress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LocalNetworksTest {
    private val changes = mutableListOf<String?>()
    private val networks = LocalNetworks<String> { changes += it }

    private fun hosts(vararg texts: String): List<InetAddress> = texts.map { InetAddress.getByName(it) }

    @Test
    fun `the private IPv4 address is taken, never a public or an IPv6 one`() {
        assertEquals("192.168.1.20", LocalNetworks.localAddress(hosts("fe80::1", "192.168.1.20")))
        assertNull(LocalNetworks.localAddress(hosts("fe80::1", "2001:db8::1")))
        assertNull(LocalNetworks.localAddress(hosts("8.8.8.8")))
    }

    @Test
    fun `losing Wi-Fi and a new address are told once each`() {
        networks.changed("home", hosts("192.168.1.20"))
        networks.changed("home", hosts("192.168.1.20", "fe80::1"))
        networks.changed("home", hosts("192.168.1.21"))
        networks.lost("home")
        networks.lost("home")
        assertEquals(listOf("192.168.1.20", "192.168.1.21", null), changes)
    }

    @Test
    fun `a second Wi-Fi network does not take the place of the first`() {
        networks.changed("home", hosts("192.168.1.20"))
        networks.changed("other", hosts("10.0.0.5"))
        assertEquals("192.168.1.20", networks.address)
        networks.lost("home")
        assertEquals("10.0.0.5", networks.address)
    }
}
