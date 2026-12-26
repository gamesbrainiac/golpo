package me.nafiulis.golpo.downloads

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * SRD-327: the queue-summary notification's content, its buttons and what
 * each does to the queue, and the Android 15 `dataSync` time limit, all
 * off-device ([QueueNotification.kt] has no Android type).
 */
class QueueNotificationTest {
    private val token = "TBXSECRET0123456789"
    private val tokenedUrl = "https://tb-cdn.st/dl/abc/file.mp3?token=$token&expires=1"

    private fun summary(
        title: String = "Dracula",
        text: String = "42% · 210 MB of 500 MB · 12 min left · 2 queued",
        percent: Int? = 42,
        paused: Boolean = false,
        progressOn: Boolean = true,
        limited: Boolean = false,
    ) = QueueSummary(title, "e1", percent, text, 2, paused, progressOn, limited)

    private fun texts(c: NotificationContent): List<String> = listOf(c.title, c.text) + c.actions.map { it.label }

    // ---------------------------------------------------------------- content

    @Test
    fun `summary content shows title, percent, bytes, time left and queued with Pause and Cancel`() {
        val c = QueueNotificationContent.build(summary(), dartAttached = true)
        assertEquals("Dracula", c.title)
        assertEquals("42% · 210 MB of 500 MB · 12 min left · 2 queued", c.text)
        assertTrue(c.showProgress)
        assertEquals(42, c.progress)
        assertFalse(c.indeterminate)
        assertTrue(c.ongoing)
        assertEquals(QueueNotificationContent.ACTIVE_ID, c.id)
        assertEquals(listOf("Pause Dracula", "Cancel Dracula"), c.actions.map { it.label })
        assertEquals(listOf(QueueCommand.PAUSE, QueueCommand.CONFIRM_CANCEL), c.actions.map { it.command })
        // Pause acts in the background; Cancel opens the app's confirmation.
        assertEquals(listOf(false, true), c.actions.map { it.opensApp })
    }

    @Test
    fun `unknown size gives an indeterminate bar`() {
        val c = QueueNotificationContent.build(summary(percent = null, text = "2 queued"), dartAttached = true)
        assertTrue(c.showProgress)
        assertTrue(c.indeterminate)
    }

    @Test
    fun `paused summary offers Resume on its own id, not ongoing`() {
        val c = QueueNotificationContent.build(summary(paused = true, text = "Paused"), dartAttached = true)
        assertEquals(QueueNotificationContent.PAUSED_ID, c.id)
        assertFalse(c.ongoing)
        assertFalse(c.showProgress)
        assertEquals(listOf("Resume Dracula", "Cancel Dracula"), c.actions.map { it.label })
        assertFalse(c.actions.first().opensApp)
    }

    @Test
    fun `without the app Resume opens it`() {
        val c = QueueNotificationContent.build(summary(paused = true), dartAttached = false)
        assertEquals(QueueCommand.RESUME, c.actions.first().command)
        assertTrue(c.actions.first().opensApp)
    }

    @Test
    fun `progress switch off gives the minimal system-required notification`() {
        val c = QueueNotificationContent.build(summary(progressOn = false), dartAttached = true)
        assertEquals(QueueNotificationContent.MINIMAL_TITLE, c.title)
        assertEquals(QueueNotificationContent.MINIMAL_TEXT, c.text)
        assertFalse(c.showProgress)
        assertTrue(c.actions.isEmpty())
        assertTrue(c.ongoing)
        assertEquals(QueueNotificationContent.ACTIVE_ID, c.id)
        assertFalse(texts(c).any { it.contains("Dracula") })
    }

    @Test
    fun `time limit says the transfers go on when Android allows`() {
        val c = QueueNotificationContent.build(summary(limited = true), dartAttached = true)
        assertTrue(c.text.endsWith(QueueNotificationContent.LIMITED_TEXT))
    }

    @Test
    fun `channel map is read and checked`() {
        val s = QueueSummary.fromChannel(
            mapOf(
                "progress" to true, "title" to "Dracula", "entryId" to "e1", "percent" to 42,
                "text" to "42%", "queued" to 2, "paused" to false,
            ),
        )!!
        assertEquals("Dracula", s.title)
        assertEquals("e1", s.entryId)
        assertEquals(42, s.percent)
        assertEquals(2, s.queued)
        assertNull(QueueSummary.fromChannel(mapOf("title" to "x")))
        assertNull(QueueSummary.fromChannel(null))
        val odd = QueueSummary.fromChannel(mapOf("progress" to true, "entryId" to "../x", "percent" to 900, "queued" to -3))!!
        assertNull(odd.entryId)
        assertEquals(100, odd.percent)
        assertEquals(0, odd.queued)
    }

    @Test
    fun `fallback summary comes from the running transfers, determinate when sizes are known`() {
        val s = QueueSummary.fallback(
            listOf(RunningTransfer("e1/0", "Dracula", 210, 500), RunningTransfer("e2/0", "Emma", 0, 0)),
            progressOn = true,
        )!!
        assertEquals("Dracula", s.title)
        assertEquals("e1", s.entryId)
        assertEquals(42, s.percent)
        assertEquals("42% · 1 more downloading", s.text)
        val unknown = QueueSummary.fallback(listOf(RunningTransfer("e2/0", "Emma", 10, 0)), progressOn = true)!!
        assertNull(unknown.percent)
        assertTrue(QueueNotificationContent.build(unknown, true).indeterminate)
        assertNull(QueueSummary.fallback(emptyList(), progressOn = true))
    }

    // ------------------------------------------------------------ no secrets

    @Test
    fun `no URL or token reaches any text, from the Dart summary or the engine's own`() {
        val fromDart = QueueSummary.fromChannel(
            mapOf("progress" to true, "title" to "Dracula $tokenedUrl", "text" to "42% $tokenedUrl key=$token", "queued" to 1),
        )!!
        val fromEngine = QueueSummary.fallback(listOf(RunningTransfer("e1/0", tokenedUrl, 1, 2)), progressOn = true)!!
        for (s in listOf(fromDart, fromEngine)) {
            for (paused in listOf(false, true)) for (attached in listOf(false, true)) {
                val c = QueueNotificationContent.build(s.copy(paused = paused), attached)
                for (t in texts(c)) {
                    assertFalse(t, t.contains(token))
                    assertFalse(t, t.contains("://"))
                    assertFalse(t, t.contains("tb-cdn"))
                    assertFalse(t, t.contains("?"))
                }
            }
        }
        assertEquals("Dracula", fromDart.title)
        assertEquals(QueueNotificationContent.DEFAULT_TITLE, QueueNotificationContent.build(fromEngine, true).title)
    }

    @Test
    fun `safe text keeps ordinary titles and cuts long ones`() {
        assertEquals("AC/DC: Live at 5 & 6", NotificationText.safe("AC/DC: Live at 5 & 6", "x"))
        assertEquals("Les Misérables", NotificationText.safe("Les\u0000 Misérables", "x"))
        assertEquals("x", NotificationText.safe("www.example.com/a?b=c", "x"))
        assertEquals("x", NotificationText.safe(null, "x"))
        val long = NotificationText.safe("a".repeat(500), "x")
        assertEquals(NotificationText.MAX_LENGTH, long.length)
    }

    @Test
    fun `the Android glue builds notification text only from the safe content`() {
        // Pinned by source: QueueNotifications.build sets title, text and
        // action labels only from NotificationContent, never from a spec.
        val source = File("src/main/kotlin/me/nafiulis/golpo/downloads/QueueNotifications.kt").readText()
        assertFalse(source.contains(".url"))
        assertFalse(source.contains("headers"))
        assertTrue(source.contains(".setContentTitle(content.title)"))
    }

    // --------------------------------------------------------------- actions

    private class FakeDart(override var attached: Boolean) : DartQueueLink {
        val sent = mutableListOf<Pair<QueueCommand, String?>>()
        val kept = mutableListOf<Triple<QueueCommand, String?, List<String>>>()
        override fun send(command: QueueCommand, entryId: String?) {
            sent.add(command to entryId)
        }

        override fun keep(command: QueueCommand, entryId: String?, transferIds: List<String>) {
            kept.add(Triple(command, entryId, transferIds))
        }
    }

    private class FakeEngine(val running: List<String>) : QueueEngine {
        var pauses = 0
        override fun pauseAllRunning(): List<String> {
            pauses++
            return running
        }
    }

    @Test
    fun `intent actions map to commands and nothing else`() {
        for (c in QueueCommand.values()) assertEquals(c, QueueCommand.fromIntentAction(c.intentAction))
        assertNull(QueueCommand.fromIntentAction(null))
        assertNull(QueueCommand.fromIntentAction("android.intent.action.MAIN"))
        assertNull(QueueCommand.fromIntentAction("me.nafiulis.golpo.downloads.QUEUE_DELETE"))
        assertEquals(listOf("pause", "resume", "confirmCancel"), QueueCommand.values().map { it.wire })
    }

    @Test
    fun `with the app attached every button goes to it`() {
        val dart = FakeDart(attached = true)
        val engine = FakeEngine(listOf("e1/0"))
        val router = QueueActionRouter(dart, engine)
        for (c in QueueCommand.values()) router.handle(c, "e1")
        assertEquals(QueueCommand.values().map { it to "e1" }, dart.sent)
        assertEquals(0, engine.pauses)
        assertTrue(dart.kept.isEmpty())
    }

    @Test
    fun `without the app Pause pauses the engine and keeps the ids for the app`() {
        val dart = FakeDart(attached = false)
        val engine = FakeEngine(listOf("e1/0", "e2/3"))
        QueueActionRouter(dart, engine).handle(QueueCommand.PAUSE, "e1")
        assertEquals(1, engine.pauses)
        assertEquals(listOf(Triple(QueueCommand.PAUSE, "e1", listOf("e1/0", "e2/3"))), dart.kept)
        assertTrue(dart.sent.isEmpty())
    }

    @Test
    fun `without the app Resume and Cancel are kept, never acted on here`() {
        val dart = FakeDart(attached = false)
        val engine = FakeEngine(listOf("e1/0"))
        val router = QueueActionRouter(dart, engine)
        router.handle(QueueCommand.RESUME, null)
        router.handle(QueueCommand.CONFIRM_CANCEL, "e1")
        assertEquals(0, engine.pauses)
        assertEquals(listOf(QueueCommand.RESUME, QueueCommand.CONFIRM_CANCEL), dart.kept.map { it.first })
    }

    // ------------------------------------------------------------ time limit

    private class MapStore : FlagStore {
        val map = HashMap<String, Long>()
        override fun getLong(key: String): Long? = map[key]
        override fun putLong(key: String, value: Long?) {
            if (value == null) map.remove(key) else map[key] = value
        }
    }

    private class FakeEffects : StopEffects {
        val told = mutableListOf<String>()
        var refreshes = 0
        override fun tellDart(transferId: String) {
            told.add(transferId)
        }

        override fun refreshSummary() {
            refreshes++
        }
    }

    @Test
    fun `the time limit stops promotion until the app is opened, and tells Dart`() {
        val store = MapStore()
        val limit = ForegroundTimeLimit(store) { 1234L }
        val effects = FakeEffects()
        val handler = WorkStopHandler(limit, effects)
        assertTrue(limit.mayPromote())

        handler.onStopped("e1/0", ForegroundTimeLimit.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT)
        assertFalse(limit.mayPromote())
        assertTrue(limit.exhausted)
        assertEquals(listOf("e1/0"), effects.told)
        assertEquals(1, effects.refreshes)
        assertEquals(1234L, store.map[ForegroundTimeLimit.KEY])

        // Kept across processes: a new instance over the same store agrees.
        assertFalse(ForegroundTimeLimit(store) { 0L }.mayPromote())

        limit.onForegrounded()
        assertTrue(limit.mayPromote())
        assertTrue(store.map.isEmpty())
    }

    @Test
    fun `other stop reasons change nothing`() {
        val limit = ForegroundTimeLimit(MapStore()) { 1L }
        val effects = FakeEffects()
        val handler = WorkStopHandler(limit, effects)
        for (reason in listOf(-512, -256, 1, 2, 3, 7, 10, 13)) handler.onStopped("e1/0", reason)
        assertTrue(limit.mayPromote())
        assertTrue(effects.told.isEmpty())
        assertEquals(0, effects.refreshes)
    }

    @Test
    fun `a second timeout keeps the first time`() {
        var now = 10L
        val store = MapStore()
        val limit = ForegroundTimeLimit(store) { now }
        limit.onWorkStopped(ForegroundTimeLimit.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT)
        now = 99L
        assertTrue(limit.onWorkStopped(ForegroundTimeLimit.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT))
        assertEquals(10L, store.map[ForegroundTimeLimit.KEY])
    }

    @Test
    fun `the timeout constant matches WorkManager`() {
        assertEquals(androidx.work.WorkInfo.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT, ForegroundTimeLimit.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT)
    }

    @Test
    fun `a system stop keeps the stored request so the queue stays resumable`() {
        // runStored rethrows a cancellation without deleting the request
        // (the path the timeout takes): pinned by source.
        val source = File("src/main/kotlin/me/nafiulis/golpo/downloads/TransferWorker.kt").readText()
        assertTrue(source.contains("} catch (e: CancellationException) {\n            throw e\n        }"))
        assertTrue(source.contains("QueueNotifications.stopHandler(applicationContext).onStopped(id, stopReason)"))
        assertTrue(source.contains("if (!QueueNotifications.timeLimit(applicationContext).mayPromote())"))
    }

    // ------------------------------------------------- SRD-330: outside the app

    @Test
    fun `hostile titles never reach the text, the buttons or the spoken sentence`() {
        val hostile = listOf(
            "Dracula\n\u202EEvil\u202C\u0007",
            "https://cdn.example/x.mp3?token=SENTINEL",
            "cdn.example.com/a/b",
            "tb-cdn.st",
            "192.168.1.5:8080",
            "me@example.com",
            "/var/mobile/Containers/SENTINEL/part",
            "~/Library/SENTINEL",
            "C:\\Users\\SENTINEL",
            "Dracula token=SENTINEL",
            "a".repeat(5000),
            "ab.".repeat(2000),
        )
        for (title in hostile) {
            for (paused in listOf(false, true)) {
                // As the Dart side sends it: through the channel's reader, which filters again.
                val sent = QueueSummary.fromChannel(
                    mapOf(
                        "progress" to true, "title" to title, "entryId" to "e1", "percent" to 42,
                        "text" to "42% · $title", "queued" to 2, "paused" to paused,
                        "spoken" to "Downloading $title, 42 percent",
                    ),
                )!!
                val c = QueueNotificationContent.build(sent, dartAttached = true)
                val shown = texts(c) + c.spoken
                for (t in shown) {
                    assertFalse("$t from $title", t.contains("SENTINEL") || t.contains("example") || t.contains("tb-cdn"))
                    assertFalse("$t from $title", t.contains("\u202E") || t.contains("\n") || t.contains("\u0007"))
                    assertFalse("$t from $title", t.contains("://") || t.contains("192.168") || t.contains("/var/"))
                    assertTrue("$t is cut", t.length <= NotificationText.MAX_SPOKEN)
                }
                for (a in c.actions) assertTrue("button ${a.label}", a.label.length <= "Resume ".length + NotificationText.MAX_BUTTON_TITLE)
            }
        }
    }

    @Test
    fun `a title that is only an address leaves the fixed words`() {
        val c = QueueNotificationContent.build(summary(title = "https://cdn.example/x?token=SENTINEL"), dartAttached = true)
        assertEquals(QueueNotificationContent.DEFAULT_TITLE, c.title)
        assertEquals(listOf("Pause", "Cancel"), c.actions.map { it.label })
    }

    @Test
    fun `titles that only look odd stay`() {
        assertEquals("Mr.Hyde", NotificationText.safe("Mr.Hyde", "x"))
        assertEquals("Vol.2: The End", NotificationText.safe("Vol.2: The End", "x"))
        assertEquals("Dracula", NotificationText.safe("Drac\u202Eula", "x"))
    }

    @Test
    fun `the notification is read as one sentence and its buttons name the title`() {
        val c = QueueNotificationContent.build(
            summary().copy(spoken = "Downloading Dracula, 42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued"),
            dartAttached = true,
        )
        assertEquals("Downloading Dracula, 42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued", c.spoken)
        assertEquals(listOf("Pause Dracula", "Cancel Dracula"), c.actions.map { it.label })
        val long = QueueNotificationContent.build(summary(title = "The Adventures of Sherlock Holmes"), dartAttached = true)
        assertEquals("Pause The Adventures of Sherl…", long.actions[0].label)
    }

    @Test
    fun `the minimal notification names nothing and offers no button`() {
        val c = QueueNotificationContent.build(summary(title = "Dracula", progressOn = false), dartAttached = true)
        assertEquals("Golpo", c.title)
        assertTrue(c.actions.isEmpty())
        assertEquals("", c.spoken)
    }
}
