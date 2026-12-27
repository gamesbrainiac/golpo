package me.nafiulis.golpo.downloads

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.net.InetAddress

/**
 * add-reference-plugins task 4.19 (design D9 point 2): the Android engine's
 * private-address exemption for development builds. Drives the real
 * [RangeTransfer] and [HopPolicy] over a fake network, with the spec parsed
 * by the real [TransferSpec.parse] from a `start` map as Dart sends it in a
 * development build. (These JVM tests compile the DEBUG source set's
 * `DevHostExemptions`; the release and profile ones accept nothing, which
 * the app's `android_dev_hosts_test.dart` pins by source.)
 *
 * Cases: a listed name at the configured address connects; a listed name
 * at another private address, an unlisted name at the configured address,
 * a listed name with the configured AND another private address, and a
 * redirect from a listed name to an unlisted one at the configured address
 * are all refused before any connection to them; the same map in a build
 * that is not debuggable is ignored; malformed values mean no exemption;
 * port 8443 stays refused; the exemption survives the encrypted store's
 * round trip and never appears without the keys.
 */
class DevHostExemptionTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val store = "mock-store.golpo.test"
    private val configured = "10.0.2.2"
    private val staging by lazy { StagingDirectory(File(temp.root, "Downloads")) }

    private class FakeNet(private val dns: Map<String, List<String>>) : HostResolver, HopTransport {
        val lookups = ArrayList<String>()
        val connected = ArrayList<Pair<String, List<InetAddress>>>()
        val responses = ArrayDeque<String>()

        override fun lookup(host: String): List<InetAddress> {
            lookups.add(host)
            val answer = dns[host] ?: throw IOException("no such host")
            return answer.map { InetAddress.getByName(it) }
        }

        override fun exchange(
            host: String,
            addresses: List<InetAddress>,
            head: RequestHead,
            onOpen: (Closeable) -> Unit,
        ): HttpResponse {
            connected.add(host to addresses)
            val text = responses.removeFirstOrNull() ?: throw IOException("connection refused")
            val body = if (text.startsWith("HTTP/1.1 200")) "0123456789".toByteArray() else ByteArray(0)
            val raw = text.replace("\n", "\r\n").toByteArray(Charsets.ISO_8859_1) + body
            return Http1.readResponse(ByteArrayInputStream(raw), Closeable {})
        }
    }

    private fun startMap(
        url: String = "https://$store/files/c1.mp3",
        names: Any? = listOf(store),
        address: Any? = configured,
        allowlist: List<String> = listOf(store, "other.golpo.test", "cdn.example.org"),
    ): Map<String, Any?> = buildMap {
        put("id", "e1/0")
        put("entryId", "e1")
        put("ordinal", 0)
        put("url", url)
        put("partFile", File(staging.root, "e1/0.part").path)
        put("expectedBytes", 10L)
        put("headers", emptyMap<String, String>())
        put("allowlist", allowlist)
        put("title", "Beacon")
        put("unmeteredOnly", false)
        if (names != null) put(DevHostExemptions.NAMES_KEY, names)
        if (address != null) put(DevHostExemptions.ADDRESS_KEY, address)
    }

    private fun parse(map: Map<String, Any?>, debuggable: Boolean = true) =
        TransferSpec.parse(map, staging, devHostsAllowed = debuggable)

    private fun run(spec: TransferSpec, net: FakeNet): NativeEvent =
        runBlocking { RangeTransfer(spec, HopPolicy(net), net, emit = {}, sleep = {}).run() }

    private val ok = "HTTP/1.1 200 OK\nContent-Length: 10\n\n"

    private fun assertRefused(event: NativeEvent) {
        assertTrue("expected a refusal, got $event", event is NativeEvent.Failed)
        assertEquals(FailureKind.unsafeLink, (event as NativeEvent.Failed).kind)
    }

    @Test
    fun aListedNameAtTheConfiguredAddressConnects() {
        val net = FakeNet(mapOf(store to listOf(configured)))
        net.responses.add(ok)
        val event = run(parse(startMap()), net)
        assertEquals(NativeEvent.Completed(10), event)
        assertEquals(listOf(store), net.connected.map { it.first })
        assertEquals(listOf(InetAddress.getByName(configured)), net.connected.single().second)
    }

    @Test
    fun aListedNameAtAnotherPrivateAddressIsRefused() {
        for (other in listOf("10.0.2.3", "192.168.1.10", "127.0.0.1", "169.254.1.1")) {
            val net = FakeNet(mapOf(store to listOf(other)))
            net.responses.add(ok)
            val event = run(parse(startMap()), net)
            assertRefused(event)
            assertTrue("refusal names the development rule", (event as NativeEvent.Failed).detail.contains(DEV_HOSTS_MARKER))
            assertTrue("nothing connected for $other", net.connected.isEmpty())
        }
    }

    @Test
    fun anUnlistedNameAtTheConfiguredAddressIsRefused() {
        val net = FakeNet(mapOf("other.golpo.test" to listOf(configured)))
        net.responses.add(ok)
        val event = run(parse(startMap(url = "https://other.golpo.test/c1.mp3")), net)
        assertRefused(event)
        assertEquals("the host resolved to a private address", (event as NativeEvent.Failed).detail)
        assertTrue(net.connected.isEmpty())
    }

    @Test
    fun aListedNameWithTheConfiguredAndAnotherPrivateAddressIsRefused() {
        val net = FakeNet(mapOf(store to listOf(configured, "10.0.2.15")))
        net.responses.add(ok)
        assertRefused(run(parse(startMap()), net))
        assertTrue(net.connected.isEmpty())
    }

    @Test
    fun aListedNameAtAPublicAddressStillConnects() {
        val net = FakeNet(mapOf(store to listOf("93.184.216.34")))
        net.responses.add(ok)
        assertEquals(NativeEvent.Completed(10), run(parse(startMap()), net))
    }

    /** `*` (any public website) never reaches a development host. */
    @Test
    fun anyWebsiteDoesNotReachADevelopmentHost() {
        for ((name, lookups) in listOf(store to 0, "librivox.org" to 1)) {
            val url = "https://$name/c1.mp3"
            val names = listOf(store, "librivox.org")
            // Every run starts without the part file of the one before.
            File(staging.root, "e1/0.part").delete()
            val net = FakeNet(mapOf(name to listOf(configured)))
            net.responses.add(ok)
            assertRefused(run(parse(startMap(url = url, names = names, allowlist = listOf("*"))), net))
            assertEquals(lookups, net.lookups.size)
            assertTrue(net.connected.isEmpty())
            // Named beside it, the name works as before.
            assertEquals(
                NativeEvent.Completed(10),
                run(parse(startMap(url = url, names = names, allowlist = listOf("*", name))), net),
            )
        }
    }

    @Test
    fun aRedirectIsCheckedAgainPerHop() {
        val net = FakeNet(mapOf(store to listOf(configured), "other.golpo.test" to listOf(configured)))
        net.responses.add("HTTP/1.1 302 Found\nLocation: https://other.golpo.test/c1.mp3\nContent-Length: 0\n\n")
        net.responses.add(ok)
        assertRefused(run(parse(startMap()), net))
        assertEquals(listOf(store, "other.golpo.test"), net.lookups)
        assertEquals("only the listed name's hop connected", listOf(store), net.connected.map { it.first })
    }

    @Test
    fun aRedirectBetweenListedNamesAtTheConfiguredAddressConnects() {
        val net = FakeNet(mapOf(store to listOf(configured), "librivox.org" to listOf(configured)))
        net.responses.add("HTTP/1.1 302 Found\nLocation: https://librivox.org/c1.mp3\nContent-Length: 0\n\n")
        net.responses.add(ok)
        val map = startMap(names = listOf(store, "librivox.org"), allowlist = listOf(store, "librivox.org"))
        assertEquals(NativeEvent.Completed(10), run(parse(map), net))
        assertEquals(listOf(store, "librivox.org"), net.connected.map { it.first })
    }

    @Test
    fun aBuildThatIsNotDebuggableIgnoresTheKeys() {
        val spec = parse(startMap(), debuggable = false)
        assertNull(spec.devHosts)
        val net = FakeNet(mapOf(store to listOf(configured)))
        net.responses.add(ok)
        val event = run(spec, net)
        assertRefused(event)
        assertEquals("the host resolved to a private address", (event as NativeEvent.Failed).detail)
        assertTrue(net.connected.isEmpty())
    }

    @Test
    fun withoutTheKeysThereIsNoExemption() {
        assertNull(parse(startMap(names = null, address = null)).devHosts)
        assertNull(parse(startMap(names = null)).devHosts)
        assertNull(parse(startMap(address = null)).devHosts)
    }

    @Test
    fun malformedValuesMeanNoExemption() {
        val bad = listOf<Pair<Any?, Any?>>(
            listOf(store) to "8.8.8.8", // public
            listOf(store) to "0.0.0.0", // unspecified
            listOf(store) to "169.254.1.1", // link-local
            listOf(store) to "100.64.0.1", // shared address space
            listOf(store) to "10.0.2.256",
            listOf(store) to "010.0.2.2",
            listOf(store) to "10.0.2",
            listOf(store) to "::1", // IPv6 is not accepted here
            listOf(store) to "::ffff:10.0.2.2",
            listOf(store) to "localhost", // never a lookup
            listOf(store) to 10,
            emptyList<String>() to configured,
            listOf("Mock-Store.golpo.test") to configured, // not in normal form
            listOf("mock-store.golpo.test.") to configured,
            listOf("*.golpo.test") to configured,
            listOf(store, 7) to configured,
            "mock-store.golpo.test" to configured,
            List(DevHostExemptions.MAX_NAMES + 1) { "h$it.golpo.test" } to configured,
        )
        for ((names, address) in bad) {
            assertNull("$names at $address", parse(startMap(names = names, address = address)).devHosts)
        }
        assertNotNull(parse(startMap(address = "127.0.0.1")).devHosts)
        assertNotNull(parse(startMap(address = "192.168.1.20")).devHosts)
    }

    @Test
    fun theDefaultPortRuleIsUnchanged() {
        val net = FakeNet(mapOf(store to listOf(configured)))
        net.responses.add(ok)
        val event = run(parse(startMap(url = "https://$store:8443/files/c1.mp3")), net)
        assertRefused(event)
        assertTrue(net.lookups.isEmpty())
    }

    @Test
    fun theAllowlistStillApplies() {
        val net = FakeNet(mapOf(store to listOf(configured)))
        net.responses.add(ok)
        assertRefused(run(parse(startMap(allowlist = listOf("cdn.example.org"))), net))
        assertTrue(net.lookups.isEmpty())
    }

    @Test
    fun theExemptionSurvivesTheStoresRoundTrip() {
        val spec = parse(startMap())
        val map = spec.toMap()
        assertEquals(listOf(store), map[DevHostExemptions.NAMES_KEY])
        assertEquals(configured, map[DevHostExemptions.ADDRESS_KEY])
        val again = TransferSpec.parse(map, staging, devHostsAllowed = true)
        assertEquals(spec, again)
        assertEquals(emptyList<String>(), spec.differingFields(again))
        // Read back by a build that is not debuggable: ignored.
        assertNull(TransferSpec.parse(map, staging, devHostsAllowed = false).devHosts)
        // A spec without the exemption writes no key.
        val plain = parse(startMap(names = null, address = null)).toMap()
        assertTrue(DevHostExemptions.NAMES_KEY !in plain && DevHostExemptions.ADDRESS_KEY !in plain)
    }
}
