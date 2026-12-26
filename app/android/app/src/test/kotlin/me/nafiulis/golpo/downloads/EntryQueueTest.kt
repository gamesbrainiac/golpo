package me.nafiulis.golpo.downloads

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.URI

/**
 * Task 3.46: one entry's files run in order inside one worker, with no Dart
 * side. The real [EntryQueue], [EntryGate], [TransferSpecStore] (minus the
 * Keystore), [TransferJournal] and [RangeTransfer] over real files; only the
 * network, the foreground service and the listener are fakes. A "process
 * death" is a cancelled run followed by a new queue with a new gate over
 * the same files.
 */
class EntryQueueTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val staging by lazy { StagingDirectory(File(temp.root, "Downloads")) }
    private val requests by lazy { File(temp.root, "requests") }
    private val store by lazy { TransferSpecStore(requests, PlainSealer, TestCodec) }
    private val journal by lazy { TransferJournal(File(temp.root, "journal")) }
    private val secret = "TEST-KEY"
    private val host = "nexus-1.weur.tb-cdn.st"

    private fun spec(ordinal: Int, of: Int = 3, entry: String = "e1", url: String = "https://$host/$ordinal?token=$secret") =
        TransferSpec(
            entryId = entry,
            ordinal = ordinal,
            url = URI(url),
            partFile = staging.partFile(entry, ordinal),
            expectedBytes = 10,
            maxBytesWhenUnknown = null,
            headers = emptyMap(),
            etag = null,
            lastModified = null,
            allowlist = Allowlist.parse(listOf("*.weur.tb-cdn.st"))!!,
            title = "Beacon",
            unmeteredOnly = false,
            entryBytes = of * 10L,
            bytesBefore = ordinal * 10L,
        )

    /** Answers by path; counts the bytes it sent per file. */
    private inner class Net : HostResolver, HopTransport {
        val asked = ArrayList<String>()
        val ranges = ArrayList<String?>()
        val status = HashMap<Int, Int>()

        /** Files whose connection breaks after so many of their bytes (0: no connection at all). */
        val breaksAt = HashMap<Int, Int>()

        /** Runs when the body of a file is read, before its bytes arrive. */
        var onBody: (Int) -> Unit = {}

        override fun lookup(host: String): List<InetAddress> = listOf(InetAddress.getByName("93.184.216.34"))

        override fun exchange(
            host: String,
            addresses: List<InetAddress>,
            head: RequestHead,
            onOpen: (Closeable) -> Unit,
        ): HttpResponse {
            val file = head.target.substring(1).substringBefore('?').toInt()
            asked.add("$file")
            val range = head.headers.firstOrNull { it.first == "Range" }?.second
            ranges.add(range)
            if (breaksAt[file] == 0) throw IOException("Unable to resolve host $host")
            val from = range?.removePrefix("bytes=")?.removeSuffix("-")?.toInt() ?: 0
            val code = status[file] ?: if (from > 0) 206 else 200
            val whole = if (code < 300) "0123456789".substring(from) else ""
            val body = breaksAt[file]?.let { whole.take((it - from).coerceAtLeast(0)) } ?: whole
            val extra = if (code == 206) "Content-Range: bytes $from-9/10\r\n" else ""
            val text = "HTTP/1.1 $code X\r\nETag: \"v$file\"\r\n${extra}Content-Length: ${whole.length}\r\n\r\n$body"
            val response = Http1.readResponse(ByteArrayInputStream(text.toByteArray()), Closeable {})
            onBody(file)
            return response
        }
    }

    private inner class Fx(val net: Net = Net()) : QueueEffects {
        val begun = ArrayList<String>()
        var promotions = 0
        var held = false
        val events = ArrayList<String>()
        val percents = ArrayList<Int?>()
        val storedWhenTold = ArrayList<List<Int>>()
        var free: Long? = null
        var app = false
        var attached = false
        var active = false
        var idles = 0
        var beforeFile: (Int) -> Unit = {}

        override suspend fun beginFile(spec: TransferSpec) {
            active = true
            begun.add(spec.id)
            if (!held) {
                held = true
                promotions++
            }
            beforeFile(spec.ordinal)
        }

        override suspend fun transfer(spec: TransferSpec, emit: (NativeEvent) -> Unit): NativeEvent =
            RangeTransfer(
                spec, HopPolicy(net), net, sleep = {},
                emit = {
                    emit(it)
                    if (it is NativeEvent.Progress) percents.add(entryProgress(spec, it.bytesDone).percent())
                },
            ).run()

        override fun emit(id: String, event: NativeEvent) {
            if (event is NativeEvent.Progress) return
            storedWhenTold.add(store.ordinals("e1"))
            events.add("$id ${event.javaClass.simpleName}")
        }

        override fun endFile() {
            active = false
            idles++
        }

        override fun freeBytes() = free
        override fun moreMayCome() = app
        override fun appThere() = attached
    }

    private var slept = 0L
    private var onSleep: () -> Unit = {}

    private fun queue(fx: Fx, gate: EntryGate = EntryGate()) = EntryQueue("e1", store, journal, staging, gate, fx) {
        slept += it
        onSleep()
    }

    private fun save(vararg ordinals: Int) = ordinals.forEach { store.save(spec(it)) }

    private fun nothingStored() = assertEquals(emptyList<String>(), requests.list()!!.toList())

    @Test
    fun `every stored file runs in order under one foreground service, with no app`() = runBlocking {
        // Stored out of order, and more than nine: by number, not by name.
        for (o in listOf(10, 2, 0, 1, 9, 3, 4, 5, 6, 7, 8)) store.save(spec(o, of = 11))
        val fx = Fx()
        queue(fx).run()
        assertEquals((0..10).map { "e1/$it" }, fx.begun)
        assertEquals("one start for the whole title", 1, fx.promotions)
        assertEquals((0..10).map { "$it" }, fx.net.asked)
        for (o in 0..10) assertEquals(10L, journal.bytesOf("e1/$o"))
        nothingStored()
        assertFalse("nothing shows as running", fx.active)
        assertEquals("no waiting without the app", 0L, slept)
    }

    @Test
    fun `the percent is the whole title's and never goes back`() = runBlocking {
        for (o in 0..3) store.save(spec(o, of = 4))
        val fx = Fx()
        queue(fx).run()
        assertEquals(listOf(0, 25, 25, 50, 50, 75, 75, 100), fx.percents)
    }

    @Test
    fun `a request is gone before its end is told`() = runBlocking {
        save(0, 1, 2)
        val fx = Fx()
        queue(fx).run()
        assertEquals(listOf(listOf(1, 2), listOf(2), emptyList<Int>()), fx.storedWhenTold)
    }

    @Test
    fun `a death inside a file goes on from its bytes, none before it is asked for again`() = runBlocking {
        save(0, 1, 2)
        val first = Fx()
        first.net.onBody = { if (it == 1) throw CancellationException("process died") }
        try {
            queue(first).run()
            fail("cancelled")
        } catch (e: CancellationException) {
            // The process is gone.
        }
        assertEquals("the broken off file and the rest are kept", listOf(1, 2), store.ordinals("e1"))
        // Four bytes had reached the disk with the validator of that answer.
        staging.partFile("e1", 1).writeText("0123")
        journal.answered("e1/1", host, TransferJournal.Validators("\"v1\"", null))

        val second = Fx()
        queue(second).run()
        assertEquals(listOf("1", "2"), second.net.asked)
        assertEquals(listOf("bytes=4-", null), second.net.ranges)
        assertEquals("0123456789", staging.partFile("e1", 1).readText())
        assertEquals(listOf("e1/0", "e1/1", "e1/2"), journal.ids().filter { journal.bytesOf(it) != null })
        nothingStored()
    }

    @Test
    fun `a death between two files goes on with the next one`() = runBlocking {
        save(0, 1, 2)
        val first = Fx()
        first.beforeFile = { if (it == 1) throw CancellationException("process died") }
        try {
            queue(first).run()
            fail("cancelled")
        } catch (e: CancellationException) {
            // The process is gone.
        }
        assertEquals(10L, journal.bytesOf("e1/0"))
        val second = Fx()
        queue(second).run()
        assertEquals(listOf("1", "2"), second.net.asked)
        assertEquals("the new worker asks for its own service once", 1, second.promotions)
    }

    @Test
    fun `a death after the last byte but before the request went asks for nothing again`() = runBlocking {
        save(0)
        staging.partFile("e1", 0).apply { parentFile!!.mkdirs() }.writeText("0123456789")
        val fx = Fx()
        queue(fx).run()
        assertEquals(emptyList<String>(), fx.net.asked)
        assertEquals(listOf("e1/0 Completed"), fx.events)
    }

    @Test
    fun `a refused link stops the title there, skips no file and leaves no request`() = runBlocking {
        save(0, 1, 2)
        val fx = Fx()
        fx.net.status[1] = 403
        queue(fx).run()
        assertEquals("asked once, the next file not at all", listOf("0", "1"), fx.net.asked)
        assertEquals(listOf("e1/0 Completed", "e1/1 Failed"), fx.events)
        assertEquals("nothing is left when the app hears it", emptyList<Int>(), fx.storedWhenTold.last())
        assertNull(journal.bytesOf("e1/1"))
        nothingStored()
        assertFalse(fx.active)
    }

    @Test
    fun `after a failure nothing is handed over until the app starts a file`() = runBlocking {
        val gate = EntryGate()
        gate.add("e1", started = true, unmeteredOnly = false) { save(0) }
        val fx = Fx()
        fx.net.status[0] = 410
        queue(fx, gate).run()
        assertEquals(EntryGate.Added.REFUSED, gate.add("e1", started = false, unmeteredOnly = false) { save(1) })
        nothingStored()
        assertEquals(EntryGate.Added.ENQUEUE, gate.add("e1", started = true, unmeteredOnly = false) { save(0) })
        assertEquals(EntryGate.Added.QUEUED, gate.add("e1", started = false, unmeteredOnly = false) { save(1) })
    }

    @Test
    fun `with the app there the worker waits for a refreshed link and keeps its service`() = runBlocking {
        val gate = EntryGate()
        gate.add("e1", started = true, unmeteredOnly = false) { save(0) }
        val fx = Fx().apply { app = true }
        fx.net.status[0] = 403
        onSleep = {
            if (slept == 1_000L) {
                fx.net.status.clear()
                assertEquals(
                    "the waiting worker takes it",
                    EntryGate.Added.QUEUED,
                    gate.add("e1", started = true, unmeteredOnly = false) { save(0) },
                )
            }
            if (fx.events.size == 2) fx.app = false
        }
        queue(fx, gate).run()
        assertEquals(listOf("e1/0 Failed", "e1/0 Completed"), fx.events)
        assertEquals(1, fx.promotions)
    }

    @Test
    fun `the wait for the app ends`() = runBlocking {
        save(0)
        val fx = Fx().apply { app = true }
        queue(fx).run()
        assertEquals(EntryQueue.LINGER_MS, slept)
        assertFalse("nothing shows as running meanwhile", fx.active)
    }

    // ------------------------------------- the network fails without the app

    @Test
    fun `without the app a network failure keeps the title, and the next run goes on from its bytes`() = runBlocking {
        val gate = EntryGate()
        gate.add("e1", started = true, unmeteredOnly = false) { save(0, 1, 2) }
        val fx = Fx()
        fx.net.breaksAt[1] = 4
        assertEquals(EntryQueue.End.RETRY, queue(fx, gate).run())
        assertEquals("the broken off file and the rest are kept", listOf(1, 2), store.ordinals("e1"))
        assertEquals("nothing ended", listOf("e1/0 Completed"), fx.events)
        assertFalse("nothing shows as running while it waits", fx.active)
        assertEquals("the work that runs again takes it", EntryGate.Added.QUEUED, gate.add("e1", false, false) { save(2) })

        // A new process: another gate, the same files.
        val second = Fx()
        assertEquals(EntryQueue.End.DONE, queue(second).run())
        assertEquals(listOf("1", "2"), second.net.asked)
        assertEquals(listOf("bytes=4-", null), second.net.ranges)
        assertEquals("0123456789", staging.partFile("e1", 1).readText())
        nothingStored()
        assertFalse("the count starts anew", retries().exists())
    }

    private fun retries() = File(temp.root, "journal/e1.retries")

    @Test
    fun `with the app there a network failure ends as before, and the app hears it`() = runBlocking {
        save(0, 1)
        val fx = Fx().apply { attached = true }
        fx.net.breaksAt[0] = 0
        assertEquals(EntryQueue.End.DONE, queue(fx).run())
        assertEquals(listOf("e1/0 Failed"), fx.events)
        nothingStored()
        assertFalse(retries().exists())
    }

    @Test
    fun `only the network is tried again without the app`() = runBlocking {
        for (code in listOf(401, 403, 404, 410, 503)) {
            save(0, 1)
            val fx = Fx()
            fx.net.status[0] = code
            assertEquals("HTTP $code", EntryQueue.End.DONE, queue(fx).run())
            assertEquals(listOf("e1/0 Failed"), fx.events)
            nothingStored()
        }
        save(0, 1)
        assertEquals(EntryQueue.End.DONE, queue(Fx().apply { free = 1 }).run())
        nothingStored()
    }

    @Test
    fun `a network that never comes back ends the title after ten runs, across processes`() = runBlocking {
        save(0, 1)
        var runs = 0
        while (true) {
            val fx = Fx()
            fx.net.breaksAt[0] = 0
            runs++
            assertTrue("it ends", runs < 100)
            if (queue(fx).run() == EntryQueue.End.DONE) {
                assertEquals(listOf("e1/0 Failed"), fx.events)
                break
            }
        }
        assertEquals(TransferJournal.MAX_RETRIES_WITHOUT_BYTES + 1, runs)
        nothingStored()
        assertFalse(retries().exists())
    }

    @Test
    fun `new bytes start the short count anew, the long one ends it anyway`() {
        val short = TransferJournal.MAX_RETRIES_WITHOUT_BYTES
        repeat(short) { assertTrue(journal.mayRetry("e1/0", 5)) }
        assertTrue("one byte more", journal.mayRetry("e1/0", 6))
        repeat(short - 1) { assertTrue("a file begun again is nothing new", journal.mayRetry("e1/0", 3)) }
        assertFalse(journal.mayRetry("e1/0", 6))
        assertTrue("another file", journal.mayRetry("e1/1", 0))
        journal.forgetRetries("e1")
        var allowed = 0
        while (journal.mayRetry("e1/0", allowed + 1L)) allowed++
        assertEquals(TransferJournal.MAX_RETRIES, allowed)
    }

    @Test
    fun `no try is allowed that cannot be counted`() {
        val blocked = File(temp.root, "blocked").apply { writeText("a file, not a directory") }
        assertFalse(TransferJournal(blocked).mayRetry("e1/0", 5))
    }

    @Test
    fun `a stop while a title waits for its next try leaves no request and no count`() = runBlocking {
        for (cancel in listOf(false, true)) {
            save(0, 1)
            val fx = Fx()
            fx.net.breaksAt[0] = 4
            assertEquals(EntryQueue.End.RETRY, queue(fx).run())
            assertTrue(retries().exists())
            val text = retries().readText()
            assertFalse(text.contains(secret) || text.contains("tb-cdn"))
            forgetStopped(store, staging, "e1/0", deletePart = cancel, journal = journal)
            nothingStored()
            assertFalse(retries().exists())
            assertEquals(!cancel, staging.partFile("e1", 0).exists())
            // The work that still runs again finds nothing to do.
            val after = Fx()
            assertEquals(EntryQueue.End.DONE, queue(after).run())
            assertEquals(emptyList<String>(), after.net.asked)
        }
    }

    @Test
    fun `too little space stops before the next file, by the app's own rule`() = runBlocking {
        save(0, 1, 2)
        val fx = Fx()
        fx.free = 22 // 20 bytes left after the first file, plus 10%.
        fx.beforeFile = { if (it == 0) fx.free = 33 else if (it == 1) fx.free = 21 }
        queue(fx).run()
        assertEquals(listOf("0"), fx.net.asked)
        assertEquals(listOf("e1/0 Completed", "e1/1 Failed"), fx.events)
        nothingStored()
    }

    @Test
    fun `exactly enough space goes on`() = runBlocking {
        save(1, 2)
        val fx = Fx().apply { free = 22 }
        queue(fx).run()
        assertEquals(listOf("1", "2"), fx.net.asked)
    }

    @Test
    fun `an unreadable request stops the title and is deleted with the rest`() = runBlocking {
        save(0, 1)
        File(requests, "e1.0.bin").writeText("junk")
        val fx = Fx()
        queue(fx).run()
        assertEquals(emptyList<String>(), fx.net.asked)
        assertEquals(listOf("e1/0 Failed"), fx.events)
        nothingStored()
    }

    @Test
    fun `a stop deletes the requests of every file of that title only`() {
        save(0, 1, 2)
        store.save(spec(0, entry = "e10"))
        store.save(spec(0, entry = "e"))
        File(requests, "e1.2.bin.tmp").writeText("x")
        forgetStopped(store, staging, "e1/0", deletePart = false, journal = journal)
        assertEquals(listOf("e.0.bin", "e10.0.bin"), requests.list()!!.sorted())
    }

    @Test
    fun `a cancel also deletes the parts and what was remembered`() = runBlocking {
        save(0, 1)
        queue(Fx()).run()
        save(1)
        forgetStopped(store, staging, "e1/0", deletePart = true, journal = journal)
        assertFalse(staging.partFile("e1", 0).exists())
        assertFalse(staging.partFile("e1", 1).exists())
        assertEquals(emptyList<String>(), journal.ids())
    }

    // ------------------------------------------------------------- the gate

    @Test
    fun `a file handed over as the worker ends is taken by it or gets a new one`() {
        val gate = EntryGate()
        assertEquals(EntryGate.Added.ENQUEUE, gate.add("e1", true, false) { save(0) })
        assertEquals("the work enqueued takes it", EntryGate.Added.QUEUED, gate.add("e1", false, false) { save(1) })
        val worker = gate.open("e1")
        assertFalse("not while a request is stored", gate.closeIfEmpty("e1", worker) { store.ordinals("e1").isEmpty() })
        store.deleteEntry("e1")
        assertTrue(gate.closeIfEmpty("e1", worker) { store.ordinals("e1").isEmpty() })
        assertEquals(EntryGate.Added.ENQUEUE, gate.add("e1", false, false) { save(2) })
    }

    @Test
    fun `work the system stopped runs again and takes what is stored`() {
        val gate = EntryGate()
        gate.add("e1", true, false) { save(0) }
        gate.close("e1", gate.open("e1"), runsAgain = true)
        assertEquals(EntryGate.Added.QUEUED, gate.add("e1", false, false) { save(1) })
    }

    @Test
    fun `a stopped title takes nothing until it is started, and its old worker changes nothing`() {
        val gate = EntryGate()
        gate.add("e1", true, false) { save(0) }
        val old = gate.open("e1")
        gate.stop("e1")
        store.deleteEntry("e1")
        assertEquals(EntryGate.Added.REFUSED, gate.add("e1", false, false) { save(1) })
        nothingStored()
        gate.close("e1", old, runsAgain = true)
        assertEquals(EntryGate.Added.ENQUEUE, gate.add("e1", true, false) { save(0) })
    }

    @Test
    fun `a new network rule replaces the work, the same rule does not`() {
        val gate = EntryGate()
        assertFalse("nothing stored", gate.ruleChanged("e1", true) { false })
        gate.add("e1", true, unmeteredOnly = false) { save(0) }
        gate.open("e1")
        assertFalse(gate.ruleChanged("e1", false) { true })
        assertTrue(gate.ruleChanged("e1", true) { true })
        assertFalse(gate.ruleChanged("e1", true) { true })
        assertEquals(EntryGate.Added.QUEUED, gate.add("e1", false, true) { save(1) })
    }

    // ---------------------------------------------------------- the journal

    @Test
    fun `the journal holds no link, host or key, and counts for its host only`() {
        journal.answered("e1/0", host, TransferJournal.Validators("\"v1\"", null))
        val text = File(temp.root, "journal/e1.0").readText()
        assertFalse(text.contains(host) || text.contains(secret) || text.contains("tb-cdn"))
        assertEquals("\"v1\"", journal.validators("e1/0", host)!!.etag)
        assertNull("another host's bytes start again", journal.validators("e1/0", "nexus-2.weur.tb-cdn.st"))
        journal.answered("e1/0", host, TransferJournal.Validators(null, null))
        assertEquals("an answer without validators cannot be resumed", emptyList<String>(), journal.ids())
    }

    @Test
    fun `the running worker writes the validators before the bytes`() = runBlocking {
        save(0)
        val fx = Fx()
        queue(fx).run()
        assertEquals(10L, journal.bytesOf("e1/0"))
        save(1)
        val dying = object : QueueEffects by fx {
            override suspend fun transfer(spec: TransferSpec, emit: (NativeEvent) -> Unit): NativeEvent {
                emit(NativeEvent.Progress(0, "\"n\"", null))
                throw CancellationException("process died")
            }
        }
        try {
            EntryQueue("e1", store, journal, staging, EntryGate(), dying).run()
            fail("cancelled")
        } catch (e: CancellationException) {
            // The process is gone.
        }
        assertEquals("\"n\"", journal.validators("e1/1", host)!!.etag)
    }

    // ------------------------------------------------ the kept notification taps

    @Test
    fun `a Pause without the app is kept as text, for a later process`() {
        var kept = KeptActions.add(null, QueueCommand.PAUSE, "e1", listOf("e1/7", "e2/0"))
        kept = KeptActions.add(kept, QueueCommand.RESUME, null, emptyList())
        assertEquals(
            listOf(
                mapOf("action" to "pause", "entryId" to "e1", "ids" to listOf("e1/7", "e2/0")),
                mapOf("action" to "resume", "entryId" to null, "ids" to emptyList<String>()),
            ),
            KeptActions.read(kept),
        )
        assertEquals(emptyList<Any>(), KeptActions.read("bogus;e1;\npause"))
    }

    // ------------------------------------------------------- pinned by source

    @Test
    fun `the work's input is the entry id only and the worker cleans up its notification`() {
        val dir = File("src/main/kotlin/me/nafiulis/golpo/downloads")
        val channel = File(dir, "DownloadsChannel.kt").readText()
        assertTrue(channel.contains(".setInputData(workDataOf(TransferWorker.KEY_ENTRY to entryId))"))
        assertEquals(1, Regex("setInputData").findAll(channel).count())
        val worker = File(dir, "TransferWorker.kt").readText()
        assertTrue("a kept title is work that runs again", worker.contains("return Result.retry()"))
        assertTrue("told of the foreground limit only when it asked", worker.contains("Build.VERSION_CODES.S && service.asked) {\n                QueueNotifications.stopHandler("))
        assertEquals("the service is believed only through ForegroundHold", 1, Regex("setForeground\\(").findAll(worker).count())
        assertTrue(worker.contains("val held = service.ask { setForeground("))
        val end = worker.substringAfter("throw e\n        } finally {").substringBefore("\n    }\n")
        assertTrue(end.contains("noteForeground(entryId, held = false)") && end.contains("QueueNotifications.workerEnded("))
    }
}
