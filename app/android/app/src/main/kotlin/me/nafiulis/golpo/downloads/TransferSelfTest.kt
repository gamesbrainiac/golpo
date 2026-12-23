package me.nafiulis.golpo.downloads

import android.content.Context
import android.content.pm.ApplicationInfo
import androidx.work.CoroutineWorker
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.io.File
import java.net.Inet6Address
import java.net.URI

/**
 * A debug-only self-test of the native transfer engine, stage by stage,
 * for a device run without UI (SRD-316 device defect). Inert unless the
 * app is debuggable AND the trigger file exists:
 *
 * ```
 * adb shell run-as me.nafiulis.golpo sh -c 'printf "%s\n" \
 *   "url=https://archive.org/download/<item>/<file>.mp3" \
 *   "allow=archive.org" "allow=*.archive.org" "allow=*.us.archive.org" \
 *   > files/golpo-transfer-selftest'
 * adb shell am force-stop me.nafiulis.golpo
 * adb shell monkey -p me.nafiulis.golpo -c android.intent.category.LAUNCHER 1
 * adb logcat -s GolpoTransfer
 * ```
 *
 * The file is renamed to `golpo-transfer-selftest.done` when read, so the
 * test runs once per trigger. `allow=` lines are allowlist patterns in
 * normal form (as the plugin manifest declares them). Each stage logs
 * `SELFTEST <stage>: PASS|FAIL ...` under [TransferLog.TAG]:
 * `paths` (the Dart spelling of the part file is accepted), `store`
 * (Keystore-encrypted request round trip), `foreground` (a worker promoted
 * to a dataSync foreground service; logged when the work runs), `dns`
 * (lookup and address vetting of the URL's host), `hop <n>` (TLS to a
 * vetted address and the answer, following redirects under the
 * allowlist) and `get` (the first KiB of the body). Without a `url=` line
 * only the first three stages run.
 */
object TransferSelfTest {
    const val TRIGGER = "golpo-transfer-selftest"

    fun runIfRequested(context: Context) {
        if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) return
        val trigger = File(context.filesDir, TRIGGER)
        if (!trigger.isFile) return
        val lines = try {
            trigger.readLines()
        } catch (e: Exception) {
            emptyList()
        }
        trigger.renameTo(File(context.filesDir, "$TRIGGER.done"))
        Thread({ run(context.applicationContext, lines) }, "golpo-transfer-selftest").apply {
            isDaemon = true
            start()
        }
    }

    private fun pass(stage: String, detail: String = "") = TransferLog.i("SELFTEST $stage: PASS $detail".trim())

    private fun fail(stage: String, detail: String) = TransferLog.i("SELFTEST $stage: FAIL $detail")

    private fun run(context: Context, lines: List<String>) {
        val url = lines.firstOrNull { it.startsWith("url=") }?.removePrefix("url=")?.trim()
        val allow = lines.filter { it.startsWith("allow=") }.map { it.removePrefix("allow=").trim() }
        TransferLog.i("SELFTEST begin (${if (url == null) "no url" else "host ${UrlRules.parse(url)?.host}"})")
        val staging = TransferWorker.stagingDirectory(context)
        // 1. The part file path as Dart spells it (path_provider's filesDir).
        val claimed = File(File(context.filesDir, "Downloads"), "selftest/0.part").path
        val part = try {
            staging.checkClaimed(claimed, "selftest", 0).also { pass("paths") }
        } catch (e: Exception) {
            fail("paths", TransferLog.describe(e))
            return
        }
        val allowlist = Allowlist.parse(allow.ifEmpty { listOf("example.org") })
        if (allowlist == null) {
            fail("allowlist", "allow= lines are not patterns in normal form")
            return
        }
        val uri = url?.let { UrlRules.parse(it) }
        val spec = TransferSpec(
            entryId = "selftest",
            ordinal = 0,
            url = uri ?: URI("https://example.org/"),
            partFile = part,
            expectedBytes = 1024,
            maxBytesWhenUnknown = null,
            headers = emptyMap(),
            etag = null,
            lastModified = null,
            allowlist = allowlist,
            title = "Self-test",
            unmeteredOnly = false,
        )
        // 2. The encrypted request store.
        try {
            val store = TransferSpecStore(context)
            store.save(spec)
            val back = store.load(spec.id, staging)
            store.delete(spec.id)
            val differing = spec.differingFields(back)
            if (differing.isEmpty()) pass("store") else fail("store", "round trip changed: ${differing.joinToString()}")
        } catch (e: Exception) {
            fail("store", TransferLog.describe(e))
        }
        // 3. Foreground promotion, in a worker like the real one.
        try {
            WorkManager.getInstance(context).enqueue(OneTimeWorkRequestBuilder<SelfTestForegroundWorker>().build())
            TransferLog.i("SELFTEST foreground: enqueued (PASS or FAIL follows when it runs)")
        } catch (e: Exception) {
            fail("foreground", TransferLog.describe(e))
        }
        if (uri == null) {
            if (url != null) fail("url", "unreadable")
            TransferLog.i("SELFTEST end")
            return
        }
        network(spec)
        TransferLog.i("SELFTEST end")
    }

    private fun network(spec: TransferSpec) {
        val policy = HopPolicy(SystemHostResolver)
        var target = spec.url
        for (hop in 0..NativeTransferLimits.MAX_TRANSFER_REDIRECTS) {
            val stage = if (hop == 0) "dns" else "dns $hop"
            val decision = try {
                policy.check(spec, target)
            } catch (e: Exception) {
                fail(stage, "${target.host}: ${TransferLog.describe(e)}")
                return
            }
            val allowed = when (decision) {
                is HopDecision.Refused -> {
                    fail(stage, "${target.host}: refused, ${decision.reason}")
                    return
                }
                is HopDecision.Allowed -> decision
            }
            pass(stage, "${allowed.target.host}: " + allowed.addresses.joinToString(",") { if (it is Inet6Address) "IPv6" else "IPv4" })
            val head = RequestHead(
                allowed.target.host,
                allowed.target.requestTarget,
                listOf("Accept-Encoding" to "identity", "Range" to "bytes=0-1023"),
            )
            val response = try {
                PinnedTlsTransport.exchange(allowed.target.host, allowed.addresses, head) {}
            } catch (e: Exception) {
                fail("hop $hop", "${allowed.target.host}: ${TransferLog.describe(e)}")
                return
            }
            response.use {
                pass(
                    "hop $hop",
                    "${allowed.target.host}: HTTP ${it.status}, length ${it.contentLength}, " +
                        "chunked ${it.headers.all("transfer-encoding").isNotEmpty()}",
                )
                if (it.status in setOf(301, 302, 303, 307, 308)) {
                    val location = it.headers.value("location")
                    val next = location?.let { l -> UrlRules.resolve(target, l) }
                    if (next == null) {
                        fail("hop $hop", "redirect location missing or unreadable")
                        return
                    }
                    target = next
                    return@use
                }
                if (it.status != 200 && it.status != 206) {
                    fail("get", "HTTP ${it.status}")
                    return
                }
                try {
                    val buffer = ByteArray(1024)
                    var total = 0
                    while (total < buffer.size) {
                        val n = it.body.read(buffer, total, buffer.size - total)
                        if (n < 0) break
                        total += n
                    }
                    pass("get", "$total bytes")
                } catch (e: Exception) {
                    fail("get", TransferLog.describe(e))
                }
                return
            }
        }
        fail("hop", "too many redirects")
    }
}

/** Stage 3 of [TransferSelfTest]: the foreground promotion of a worker. */
class SelfTestForegroundWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        try {
            setForeground(DownloadNotifications.foregroundInfo(applicationContext, "Self-test", 0))
            TransferLog.i("SELFTEST foreground: PASS")
        } catch (e: Exception) {
            TransferLog.i("SELFTEST foreground: FAIL ${TransferLog.describe(e)}")
        }
        return Result.success()
    }
}
