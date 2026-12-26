package me.nafiulis.golpo.downloads

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import kotlin.coroutines.coroutineContext

/*
 * One entry's files as one piece of work (add-search-and-downloads task
 * 3.46, design D13 "One work per entry on Android"). Dart starts the first
 * file and hands over the ones behind it; [EntryQueue] runs what is stored
 * for the entry in order, one file at a time, inside one worker, so one
 * foreground service covers them all and nothing depends on the Dart side
 * being there. No Android type in this file: the JVM unit tests run all of
 * it over the real [TransferSpecStore] and real files.
 */

/**
 * Who takes a request that is being stored: the worker already there, or a
 * new one. A request is saved, and a worker decides that it is finished,
 * under this one lock, so a file handed over at the moment a worker ends is
 * never left behind. In memory: a new process has no worker of its own yet.
 */
class EntryGate {
    enum class Added {
        /** The entry takes no more files (it failed or was stopped): nothing was saved. */
        REFUSED,

        /** Saved; the entry's worker (running, or waiting for its network) takes it. */
        QUEUED,

        /** Saved; the caller must enqueue the entry's work, replacing what there is. */
        ENQUEUE,
    }

    private class State {
        /** The running worker, or null. */
        var worker: Any? = null

        /** Work is enqueued and has not started (again) yet. */
        var pending = false

        /** Files may be handed over behind the one Dart started. */
        var accepting = false
        var unmeteredOnly: Boolean? = null
    }

    private val states = HashMap<String, State>()

    private fun of(entryId: String) = states.getOrPut(entryId) { State() }

    /** Saves with [save]; [started]: Dart started the file (else it is handed over ahead). */
    @Synchronized
    fun add(entryId: String, started: Boolean, unmeteredOnly: Boolean, save: () -> Unit): Added {
        val s = of(entryId)
        if (!started && !s.accepting) return Added.REFUSED
        save()
        s.accepting = true
        return if (needsWork(s, unmeteredOnly)) Added.ENQUEUE else Added.QUEUED
    }

    /** The network rule of [entryId] changed: true when its work must be replaced. */
    @Synchronized
    fun ruleChanged(entryId: String, unmeteredOnly: Boolean, hasRequests: () -> Boolean): Boolean =
        hasRequests() && needsWork(of(entryId), unmeteredOnly)

    private fun needsWork(s: State, unmeteredOnly: Boolean): Boolean {
        if ((s.worker != null || s.pending) && s.unmeteredOnly == unmeteredOnly) return false
        s.pending = true
        s.unmeteredOnly = unmeteredOnly
        return true
    }

    /** Enqueuing the work failed: the next request must try again. */
    @Synchronized
    fun notEnqueued(entryId: String) {
        of(entryId).pending = false
    }

    /** A worker of [entryId] runs from now on; the answer names it. */
    @Synchronized
    fun open(entryId: String): Any = Any().also {
        val s = of(entryId)
        s.worker = it
        s.pending = false
    }

    /** Ends [worker] when [isEmpty]; true when it ended. */
    @Synchronized
    fun closeIfEmpty(entryId: String, worker: Any, isEmpty: () -> Boolean): Boolean {
        if (!isEmpty()) return false
        close(entryId, worker, runsAgain = false)
        return true
    }

    /** [worker] ended; [runsAgain]: the system stopped it and runs the work again. */
    @Synchronized
    fun close(entryId: String, worker: Any, runsAgain: Boolean) {
        val s = of(entryId)
        if (s.worker !== worker) return // stopped or replaced meanwhile
        s.worker = null
        if (runsAgain) s.pending = true
    }

    /** A file of [entryId] failed: [drop] removes the rest and nothing more is taken until Dart starts a file. */
    @Synchronized
    fun fail(entryId: String, drop: () -> Unit) {
        of(entryId).accepting = false
        drop()
    }

    /** Dart (or the notification) stops [entryId]. */
    @Synchronized
    fun stop(entryId: String) {
        states.remove(entryId)
    }
}

/**
 * What the engine remembers of a file beside its part file, for a process
 * that did not see it happen: that every byte is in (reported once to the
 * restart reconciliation), or the validators its bytes came with, so a
 * file broken off goes on with `If-Range` instead of starting again. The
 * validators count only for the host they came from. Plain text in
 * `noBackupFilesDir`: byte counts, validators (the database holds the same)
 * and a hash of the host; never a link, a header or a key.
 */
class TransferJournal(private val dir: File) {
    data class Validators(val etag: String?, val lastModified: String?)

    private fun fileOf(id: String): File {
        val (entryId, ordinal) = splitId(id) ?: throw InvalidTransferSpec("bad transfer id")
        return File(dir, "$entryId.$ordinal")
    }

    /** Every byte of [id] is in its part file. */
    fun completed(id: String, bytes: Long) = write(id, "bytes=$bytes")

    /** The bytes of [id] now come from an answer of [host] with these validators. */
    fun answered(id: String, host: String?, v: Validators) {
        val etag = safe(v.etag)
        val modified = safe(v.lastModified)
        if (host == null || (etag == null && modified == null)) return forget(id)
        write(id, listOfNotNull("host=${hash(host)}", etag?.let { "etag=$it" }, modified?.let { "modified=$it" }).joinToString("\n"))
    }

    /** The length of a completed [id], or null. */
    fun bytesOf(id: String): Long? = read(id)["bytes"]?.toLongOrNull()

    /** The validators of the partial bytes of [id] when they came from [host]. */
    fun validators(id: String, host: String?): Validators? {
        val r = read(id)
        if (host == null || r["host"] != hash(host)) return null
        return Validators(safe(r["etag"]), safe(r["modified"]))
    }

    fun forget(id: String) {
        fileOf(id).delete()
    }

    /**
     * The network broke [id] off at [bytes] of its part file while no app
     * was there: true when the title may be tried again. At most
     * [MAX_RETRIES_WITHOUT_BYTES] times in a row with nothing new, and
     * [MAX_RETRIES] times in all; kept on disk, so a new process goes on
     * counting. Not when it cannot be written down: it could loop then.
     */
    fun mayRetry(id: String, bytes: Long): Boolean {
        val file = retriesOf(splitId(id)!!.first)
        val r = read(file)
        val total = (r["total"]?.toIntOrNull() ?: 0) + 1
        val moved = r["id"] != id || bytes > (r["bytes"]?.toLongOrNull() ?: -1)
        val idle = if (moved) 1 else (r["idle"]?.toIntOrNull() ?: 0) + 1
        if (total > MAX_RETRIES || idle > MAX_RETRIES_WITHOUT_BYTES) return false
        val most = if (moved) bytes else r["bytes"]
        return write(id, file, "id=$id\nbytes=$most\nidle=$idle\ntotal=$total")
    }

    fun forgetRetries(entryId: String) {
        retriesOf(entryId).delete()
    }

    private fun retriesOf(entryId: String) = File(dir, "$entryId.retries")

    fun forgetEntry(entryId: String) {
        forgetRetries(entryId)
        for (id in ids()) if (splitId(id)?.first == entryId) forget(id)
    }

    /** The ids there is a record of, in order. */
    fun ids(): List<String> = (dir.list() ?: emptyArray())
        .map { it.replaceFirst('.', '/') }
        .mapNotNull { id -> splitId(id)?.let { id to it } }
        .sortedWith(compareBy({ it.second.first }, { it.second.second }))
        .map { it.first }

    private fun read(id: String): Map<String, String> = read(fileOf(id))

    private fun read(file: File): Map<String, String> = try {
        if (!file.isFile) emptyMap() else file.readLines().associate { it.substringBefore('=') to it.substringAfter('=', "") }
    } catch (e: IOException) {
        emptyMap()
    }

    /**
     * Best effort (a full disk): without the record the file is not reported
     * as finished, and its whole part file completes at the next start with
     * no request; a partial one starts again.
     */
    private fun write(id: String, text: String) {
        if (!write(id, fileOf(id), text)) forget(id)
    }

    private fun write(id: String, target: File, text: String): Boolean {
        try {
            dir.mkdirs()
            val temp = File(dir, target.name + ".tmp")
            temp.writeText(text)
            if (!temp.renameTo(target)) throw IOException("rename failed")
            return true
        } catch (e: IOException) {
            TransferLog.i("$id: not noted (${e.javaClass.simpleName})")
            return false
        }
    }

    private fun safe(v: String?): String? = try {
        HeaderRules.checkValidator(v)
    } catch (e: InvalidTransferSpec) {
        null
    }

    private fun hash(host: String): String =
        MessageDigest.getInstance("SHA-256").digest(host.lowercase().toByteArray())
            .take(8).joinToString("") { "%02x".format(it) }

    companion object {
        const val MAX_RETRIES_WITHOUT_BYTES = 10
        const val MAX_RETRIES = 50
    }
}

/** What the queue needs of the worker around it. */
internal interface QueueEffects {
    /** [spec] is next: the notification names it, and the foreground service is asked for when not held. */
    suspend fun beginFile(spec: TransferSpec)

    /** Moves the bytes of [spec] ([RangeTransfer]); [emit] hears every event. */
    suspend fun transfer(spec: TransferSpec, emit: (NativeEvent) -> Unit): NativeEvent

    /** To the Dart side, when there is one. */
    fun emit(id: String, event: NativeEvent)

    /** Nothing transfers now (between files, or waiting for the app's next one). */
    fun endFile()

    /** Free bytes where the part files are, or null when unknown. */
    fun freeBytes(): Long?

    /** A Dart side listens: it hears a failure and decides itself. */
    fun appThere(): Boolean

    /** The app is there and has the queue open: holding the foreground service a moment for its next file helps. */
    fun moreMayCome(): Boolean
}

/** Runs the stored requests of one entry in order. See the file comment. */
internal class EntryQueue(
    private val entryId: String,
    private val store: TransferSpecStore,
    private val journal: TransferJournal,
    private val staging: StagingDirectory,
    private val gate: EntryGate,
    private val effects: QueueEffects,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    enum class End {
        /** Nothing is left to do for the entry: every stored file is done, one failed, or it was stopped. */
        DONE,

        /** The network failed and no app is there: the requests are kept, the work must run again. */
        RETRY,
    }

    /**
     * Runs until one of [End]. A cancellation (the
     * system, a pause, a replaced work item) keeps the stored requests; who
     * stops an entry for good deletes them ([forgetStopped]).
     */
    suspend fun run(): End {
        val worker = gate.open(entryId)
        var end = End.DONE
        try {
            while (true) {
                coroutineContext.ensureActive()
                end = runFile(next(worker) ?: break)
                if (end == End.RETRY) return end
            }
            // Done, or ended by a failure: the next network failure counts anew.
            journal.forgetRetries(entryId)
            return End.DONE
        } catch (e: CancellationException) {
            gate.close(entryId, worker, runsAgain = true)
            throw e
        } finally {
            gate.close(entryId, worker, runsAgain = end == End.RETRY)
        }
    }

    /**
     * The next file, or null when the worker is done. With the app there it
     * waits up to [LINGER_MS] first: a refreshed link or a file to fetch
     * again then still finds the foreground service, which Android would
     * not let a new worker start from the background.
     */
    private suspend fun next(worker: Any): Int? {
        var waited = 0L
        while (true) {
            store.ordinals(entryId).firstOrNull()?.let { return it }
            if (waited < LINGER_MS && effects.moreMayCome()) {
                if (waited == 0L) TransferLog.i("$entryId: no file left, waiting for the app")
                sleep(LINGER_POLL_MS)
                waited += LINGER_POLL_MS
            } else if (gate.closeIfEmpty(entryId, worker) { store.ordinals(entryId).isEmpty() }) {
                return null
            }
        }
    }

    private suspend fun runFile(ordinal: Int): End {
        val id = "$entryId/$ordinal"
        var again = false
        // Decided before the request would be deleted. Only a network
        // failure: a refused link, a server's answer, storage or a rule is
        // not better a moment later, and needs the app.
        val keep = { spec: TransferSpec, event: NativeEvent ->
            again = event is NativeEvent.Failed && event.kind == FailureKind.network &&
                !effects.appThere() && journal.mayRetry(id, spec.partFile.length())
            again
        }
        val event = try {
            when (val run = runStored(id, store, staging, keep = keep) { transfer(it) }) {
                is StoredRun.Ended -> run.event
                StoredRun.Missing -> NativeEvent.Failed(FailureKind.unknown, "transfer details missing or unreadable")
                    .also { TransferLog.i("$id: failed: transfer details missing or unreadable") }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Never a silent end: Dart hears an engine failure, not a
            // network one, and the log names the exception class.
            TransferLog.i("$id: engine error ${TransferLog.describe(e)}")
            NativeEvent.Failed(FailureKind.unknown, "engine error (${e.javaClass.simpleName})")
        } finally {
            effects.endFile()
        }
        if (again) {
            TransferLog.i("$id: network failure without the app; the title is kept and tried again later")
            return End.RETRY
        }
        if (event is NativeEvent.Failed) {
            // The files behind a failed one wait for the app: none is
            // skipped, and links as old as a refused one are not tried.
            gate.fail(entryId) { store.deleteEntry(entryId) }
        }
        // Told last: the app may start this very file again at once.
        effects.emit(id, event)
        return End.DONE
    }

    private suspend fun transfer(stored: TransferSpec): NativeEvent {
        val id = stored.id
        effects.beginFile(stored)
        shortOfSpace(stored)?.let { return it }
        var noted = journal.validators(id, stored.url.host)
        val spec = noted?.let { stored.copy(etag = it.etag, lastModified = it.lastModified) } ?: stored
        val event = effects.transfer(spec) { event ->
            when (event) {
                is NativeEvent.Progress -> {
                    val v = TransferJournal.Validators(event.etag, event.lastModified)
                    if (v != noted) {
                        journal.answered(id, stored.url.host, v)
                        noted = v
                    }
                    effects.emit(id, event)
                }
                NativeEvent.Restarted -> {
                    journal.forget(id)
                    noted = null
                    effects.emit(id, event)
                }
                // The end is told by runFile, once the request is gone.
                is NativeEvent.Completed, is NativeEvent.Failed -> {}
            }
        }
        // Before the request goes: a death in between runs the file again,
        // which finds every byte there.
        if (event is NativeEvent.Completed) journal.completed(id, event.bytes)
        return event
    }

    /** The app's check before each file (`StoragePolicy`: the bytes left plus 10%), for when it is not there. */
    private fun shortOfSpace(spec: TransferSpec): NativeEvent.Failed? {
        if (spec.entryBytes <= 0) return null
        val free = effects.freeBytes() ?: return null
        val left = (spec.entryBytes - spec.bytesBefore - spec.partFile.length()).coerceAtLeast(0)
        val needed = left + (left * NativeTransferLimits.STORAGE_MARGIN_PERCENT + 99) / 100
        if (needed <= free) return null
        TransferLog.i("${spec.id}: not started: $needed bytes needed, $free free")
        return NativeEvent.Failed(FailureKind.storageFull, "not enough free space for the rest of the title")
    }

    companion object {
        /** How long a worker with nothing to do keeps the service for the app's next file. */
        const val LINGER_MS = 30_000L
        const val LINGER_POLL_MS = 250L
    }
}
