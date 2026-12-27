package me.nafiulis.golpo.downloads

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Validation of what Dart sends, and path containment of part files. */
class TransferSpecTest {
    @get:Rule
    val temp = TemporaryFolder()

    private fun staging() = StagingDirectory(File(temp.root, "Downloads"))

    private fun args(staging: StagingDirectory, change: MutableMap<String, Any?>.() -> Unit = {}): Map<String, Any?> {
        val m = mutableMapOf<String, Any?>(
            "id" to "entry-1/0",
            "entryId" to "entry-1",
            "ordinal" to 0,
            "url" to "https://librivox.org/a.mp3",
            "partFile" to File(staging.root, "entry-1/0.part").path,
            "expectedBytes" to 100L,
            "headers" to mapOf("authorization" to "Bearer t"),
            "allowlist" to listOf("librivox.org", "*.archive.org"),
            "title" to "Dracula",
            "unmeteredOnly" to true,
        )
        m.change()
        return m
    }

    private fun refused(map: Map<String, Any?>, staging: StagingDirectory = staging()) {
        try {
            TransferSpec.parse(map, staging)
            fail("accepted $map")
        } catch (e: InvalidTransferSpec) {
            // Expected.
        }
    }

    @Test
    fun acceptsAWellFormedRequest() {
        val s = staging()
        val spec = TransferSpec.parse(args(s), s)
        assertEquals("entry-1/0", spec.id)
        assertEquals(File(s.root, "entry-1/0.part"), spec.partFile)
        assertEquals(mapOf("authorization" to "Bearer t"), spec.headers)
        assertTrue(spec.unmeteredOnly)
    }

    @Test
    fun partFileMustBeTheEnginesOwnPath() {
        val s = staging()
        refused(args(s) { put("partFile", File(s.root, "entry-1/1.part").path) })
        refused(args(s) { put("partFile", File(s.root, "entry-1/../entry-1/0.part").path) })
        refused(args(s) { put("partFile", File(s.root, "../library.db").path) })
        refused(args(s) { put("partFile", "/data/data/me.nafiulis.golpo/files/golpo_library.sqlite") })
        refused(args(s) { put("partFile", "entry-1/0.part") })
        refused(args(s) { remove("partFile") })
    }

    /**
     * The SRD-316 device defect: Android's filesDir is `/data/user/0/<pkg>`,
     * a symlink to `/data/data/<pkg>`. Dart spells the part file with the
     * symlink, the engine's root is canonical; the same file must pass.
     */
    @Test
    fun theDartSpellingOfASymlinkedRootIsAccepted() {
        val real = temp.newFolder("data", "data", "pkg", "files")
        val userDir = File(temp.root, "user")
        userDir.mkdirs()
        val link = File(userDir, "0").toPath()
        try {
            java.nio.file.Files.createSymbolicLink(link, File(temp.root, "data/data").toPath())
        } catch (e: Exception) {
            return // No symlinks on this file system.
        }
        val dartFilesDir = File(link.toFile(), "pkg/files")
        val staging = StagingDirectory(File(dartFilesDir, "Downloads"))
        assertEquals(File(real, "Downloads").canonicalFile, staging.root)
        val claimed = File(dartFilesDir, "Downloads/entry-1/0.part").path
        val spec = TransferSpec.parse(args(staging) { put("partFile", claimed) }, staging)
        assertEquals(File(real, "Downloads/entry-1/0.part").canonicalPath, spec.partFile.path)
        // Still exactly that file: another entry or a dot segment is refused.
        refused(args(staging) { put("partFile", File(dartFilesDir, "Downloads/entry-2/0.part").path) }, staging)
        refused(args(staging) { put("partFile", File(dartFilesDir, "Downloads/./entry-1/0.part").path) }, staging)
        refused(args(staging) { put("partFile", File(dartFilesDir, "x/../Downloads/entry-1/0.part").path) }, staging)
    }

    @Test
    fun redirectLocationsWithCharactersUriRefusesStillResolve() {
        val base = java.net.URI("https://archive.org/download/item/a.mp3")
        assertEquals(
            "https://ia800.us.archive.org/1/items/item/a%7Cb.mp3",
            UrlRules.resolve(base, "https://ia800.us.archive.org/1/items/item/a|b.mp3").toString(),
        )
        assertEquals(
            "https://archive.org/download/item/b%C3%BC.mp3",
            UrlRules.resolve(base, "b\u00fc.mp3").toString(),
        )
        assertEquals("https://archive.org/x?y=1", UrlRules.resolve(base, "/x?y=1").toString())
        // A host that would need encoding stays refused.
        val uri = UrlRules.parse("https://b\u00fccher.example/")!!
        assertTrue(UrlRules.check(uri, Allowlist.parse(listOf("xn--bcher-kva.example"))!!) is UrlDecision.Refused)
    }

    @Test
    fun logLinesCarryNoPathsQueriesOrSecrets() {
        val line = TransferLog.describe(
            java.io.FileNotFoundException("/data/user/0/pkg/files/Downloads/e/0.part: open failed: EACCES"),
        )
        assertFalse(line, line.contains("/data"))
        assertTrue(line, line.startsWith("FileNotFoundException"))
        val q = TransferLog.clean("GET https://archive.org/a.mp3?token=abc failed")
        assertFalse(q, q.contains("token") || q.contains("abc") || q.contains("a.mp3"))
        val auth = TransferLog.clean("header Authorization: Bearer xyz")
        assertFalse(auth, auth.contains("xyz"))
    }

    @Test
    fun hostileEntryIdsAndOrdinalsNeverBecomePaths() {
        val s = staging()
        for (bad in listOf("..", "../x", "a/b", "", "a b", "a.b", "x".repeat(65), "é")) {
            refused(
                args(s) {
                    put("entryId", bad)
                    put("id", "$bad/0")
                    put("partFile", File(s.root, "$bad/0.part").path)
                },
            )
        }
        refused(args(s) { put("ordinal", -1) })
        refused(args(s) { put("ordinal", 500) })
        refused(args(s) { put("id", "entry-1/1") })
    }

    @Test
    fun symlinkOutOfTheStagingDirectoryIsRefused() {
        val s = staging()
        s.root.mkdirs()
        val outside = temp.newFolder("outside")
        val link = File(s.root, "entry-1").toPath()
        try {
            java.nio.file.Files.createSymbolicLink(link, outside.toPath())
        } catch (e: Exception) {
            return // No symlinks on this file system.
        }
        refused(args(s))
    }

    @Test
    fun headersFollowThePluginContract() {
        val s = staging()
        for (bad in listOf(
            mapOf("host" to "evil.com"),
            mapOf("Range" to "bytes=0-"),
            mapOf("proxy-authorization" to "x"),
            mapOf("x-a" to "a\r\nx-b: b"),
            mapOf("x a" to "b"),
            mapOf("x-a" to ""),
            mapOf("x-a" to " lead"),
            mapOf("connection" to "keep-alive"),
            (1..17).associate { "x-$it" to "v" },
        )) {
            refused(args(s) { put("headers", bad) })
        }
    }

    @Test
    fun sizesAndValidatorsAreBounded() {
        val s = staging()
        refused(args(s) { put("expectedBytes", -1L) })
        refused(args(s) { put("expectedBytes", NativeTransferLimits.MAX_FILE_BYTES + 1) })
        refused(args(s) { put("maxBytesWhenUnknown", 10L) }) // only with expectedBytes 0
        refused(
            args(s) {
                put("expectedBytes", 0L)
                put("maxBytesWhenUnknown", NativeTransferLimits.MAX_UNKNOWN_SIZE_BYTES + 1)
            },
        )
        refused(args(s) { put("etag", "\"a\"\r\nx: y") })
        val unknown = TransferSpec.parse(
            args(s) {
                put("expectedBytes", 0L)
                put("maxBytesWhenUnknown", 1000L)
            },
            s,
        )
        assertTrue(unknown.unknownSize)
        assertEquals(1000L, unknown.limit)
    }

    @Test
    fun allowlistMustBeInNormalForm() {
        val s = staging()
        refused(args(s) { put("allowlist", listOf("LibriVox.org")) })
        refused(args(s) { put("allowlist", listOf("bücher.example")) })
        for (bad in listOf("**", "*.*", "*x", "*.", "*.com.", "* ")) {
            refused(args(s) { put("allowlist", listOf(bad)) })
        }
        refused(args(s) { put("allowlist", listOf("*", "*")) })
        val any = TransferSpec.parse(args(s) { put("allowlist", listOf("*", "librivox.org")) }, s)
        assertEquals(listOf("*", "librivox.org"), any.allowlist.patterns.map { it.toString() })
        refused(args(s) { put("allowlist", listOf("org")) })
        refused(args(s) { put("allowlist", listOf("a.*.org")) })
        refused(args(s) { put("allowlist", listOf("localhost.localdomain")) })
        refused(args(s) { put("allowlist", listOf("librivox.org", "librivox.org")) })
        refused(args(s) { put("allowlist", listOf("127.0.0.1")) })
        refused(args(s) { put("allowlist", (1..65).map { "h$it.example" }) })
        refused(args(s) { remove("allowlist") })
    }

    @Test
    fun ids() {
        assertEquals("e" to 3, splitId("e/3"))
        assertNull(splitId("e/03"))
        assertNull(splitId("../x/1"))
        assertNull(splitId("e/1/2"))
        assertNull(splitId("e/-1"))
        assertNull(splitId("e/500"))
        assertFalse(staging().contains(staging().root))
    }
}
