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
        refused(args(s) { put("allowlist", listOf("*")) })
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
