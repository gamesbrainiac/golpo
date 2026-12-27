package me.nafiulis.golpo.downloads

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.InetAddress

/**
 * The shared vectors (`app/test/platform/downloads/fixtures/
 * transfer_security_vectors.json`), the same file `android_engine_test.dart`
 * checks the Dart rules against: host matching, URL checks and address
 * ranges must give the Dart answer, except where a vector names a stricter
 * native answer (`native`), which may only ever refuse more.
 */
@Suppress("UNCHECKED_CAST")
class SecurityVectorsTest {
    private val vectors = TestJson.vectors()

    @Test
    fun hostNormalisationMatchesDart() {
        val failures = ArrayList<String>()
        for (section in listOf("hosts", "anyHosts")) {
            for (v in vectors[section] as List<Map<String, Any?>>) {
                val host = v["host"] as String
                val expected = v["normalized"] as String?
                val got = HostRules.normalizeHostName(host)
                if (got != expected) failures.add("$host: Dart $expected, Kotlin $got")
            }
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }

    @Test
    fun hostMatchingMatchesDart() = checkHosts("hostPatterns", "hosts")

    /** `*`, any public website: the matcher checks the host's shape itself. */
    @Test
    fun anyWebsiteHostMatchingMatchesDart() = checkHosts("anyHostPatterns", "anyHosts")

    private fun checkHosts(patterns: String, hosts: String) {
        val allowlist = Allowlist.parse(vectors[patterns] as List<String>)
        assertNotNull("patterns in normal form", allowlist)
        val failures = ArrayList<String>()
        for (v in vectors[hosts] as List<Map<String, Any?>>) {
            val host = v["host"] as String
            val expected = v["allowed"] as Boolean
            if (allowlist!!.allowsHost(host) != expected) failures.add("$host: Dart $expected")
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }

    @Test
    fun urlChecksMatchDartOrRefuseMore() = checkUrls("urlPatterns", "urls")

    @Test
    fun anyWebsiteUrlChecksMatchDartOrRefuseMore() = checkUrls("anyHostPatterns", "anyUrls")

    private fun checkUrls(patterns: String, urls: String) {
        val allowlist = Allowlist.parse(vectors[patterns] as List<String>)!!
        val failures = ArrayList<String>()
        for (v in vectors[urls] as List<Map<String, Any?>>) {
            val url = v["url"] as String
            val dart = v["allowed"] as Boolean
            val native = v["native"] as Boolean? ?: dart
            // The native side may be stricter, never laxer.
            assertTrue("$url: a native answer may only refuse more", !native || dart)
            val uri = UrlRules.parse(url)
            val got = uri != null && UrlRules.check(uri, allowlist) is UrlDecision.Allowed
            if (got != native) failures.add("$url: expected $native (Dart $dart), Kotlin $got")
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }

    @Test
    fun addressRangesMatchDart() {
        val failures = ArrayList<String>()
        for (v in vectors["addresses"] as List<Map<String, Any?>>) {
            val text = v["address"] as String
            // Literal text only: getByName parses it without any lookup.
            assertTrue(text, Regex("^[0-9A-Fa-f:.]+$").matches(text))
            val got = AddressRules.classify(InetAddress.getByName(text)).name
            if (got != v["category"]) failures.add("$text: Dart ${v["category"]}, Kotlin $got")
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }

    @Test
    fun everyCategoryButPublicIsRefused() {
        for (c in AddressCategory.values()) assertEquals(c == AddressCategory.public, c.isPublic)
    }
}
