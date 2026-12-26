package me.nafiulis.golpo.downloads

/*
 * The queue-summary progress notification's logic (add-search-and-downloads
 * task 3.27, design D13 and D16), with no Android type in it so the JVM unit
 * tests run all of it: what the summary says, which actions it offers and
 * what each action does to the queue, and the Android 15 `dataSync` time
 * limit. [QueueNotifications] and [DownloadActionReceiver] are the Android
 * glue around it.
 *
 * Text rule (lock screen, add-librivox-debrid D10): titles and counts only.
 * Every text that reaches the notification goes through [NotificationText.safe],
 * which drops anything that looks like a link, a query or a credential, so a
 * TorBox link (its query carries the listener's key) can never be shown even
 * if one were passed as a title.
 */

/** One summary of the whole queue, as the Dart side sends it (`summary`). */
data class QueueSummary(
    /** The current title; empty when unknown. */
    val title: String,
    /** The entry the current title belongs to (for "Cancel <title>"), or null. */
    val entryId: String?,
    /** Percent of the current title, 0 to 100, or null when its size is unknown. */
    val percent: Int?,
    /** The line under the title as the Dart side wrote it (percent, bytes, time left, queued). */
    val text: String,
    /** Titles waiting behind the current one. */
    val queued: Int,
    /** Every transfer was paused from the notification: the action is "Resume". */
    val paused: Boolean,
    /** The "Download progress" switch: off gives the minimal system-required notification. */
    val progressOn: Boolean,
    /** Android ended the foreground time of the transfers: they go on when it allows. */
    val limited: Boolean = false,
    /** The whole notification as one sentence for a screen reader (sizes and times in words); empty when none was sent. */
    val spoken: String = "",
) {
    companion object {
        /** Reads the channel's map; null when a required value is missing or of the wrong type. */
        fun fromChannel(map: Map<*, *>?): QueueSummary? {
            if (map == null) return null
            val progressOn = map["progress"] as? Boolean ?: return null
            val paused = map["paused"] as? Boolean ?: false
            val queued = (map["queued"] as? Number)?.toInt()?.coerceIn(0, NativeTransferLimits.MAX_FILES) ?: 0
            val percent = (map["percent"] as? Number)?.toInt()?.coerceIn(0, 100)
            val entryId = (map["entryId"] as? String)?.takeIf { TransferIds.isEntryId(it) }
            return QueueSummary(
                title = NotificationText.safe(map["title"] as? String, ""),
                entryId = entryId,
                percent = percent,
                text = NotificationText.safe(map["text"] as? String, ""),
                queued = queued,
                paused = paused,
                progressOn = progressOn,
                limited = map["limited"] as? Boolean ?: false,
                spoken = NotificationText.safe(map["spoken"] as? String, "", NotificationText.MAX_SPOKEN),
            )
        }

        /**
         * The summary the engine makes on its own when the Dart side has
         * sent none (the process was started again by WorkManager with no
         * app): the first running transfer's title and percent, and how many
         * more run. Null when nothing runs. Only titles and byte counts are
         * read from [running]; never a link.
         */
        fun fallback(running: List<RunningTransfer>, progressOn: Boolean, limited: Boolean = false): QueueSummary? {
            val first = running.firstOrNull() ?: return null
            val percent = first.percent()
            val more = running.size - 1
            val parts = ArrayList<String>()
            if (percent != null) parts.add("$percent%")
            if (more > 0) parts.add(if (more == 1) "1 more downloading" else "$more more downloading")
            return QueueSummary(
                title = NotificationText.safe(first.title, ""),
                entryId = TransferIds.entryOf(first.id),
                percent = percent,
                text = parts.joinToString(" · "),
                queued = 0,
                paused = false,
                progressOn = progressOn,
                limited = limited,
            )
        }
    }
}

/** What a running entry tells the notification: the id of the file it is at, its title and bytes, never a request. */
data class RunningTransfer(val id: String, val title: String, val bytesDone: Long, val expectedBytes: Long) {
    fun percent(): Int? =
        if (expectedBytes > 0) (bytesDone * 100 / expectedBytes).toInt().coerceIn(0, 100) else null
}

/**
 * How far the whole entry of [spec] is with [bytes] of this file there: the
 * files before it are complete, as an entry runs in order. The file alone
 * when the entry's size was not told.
 */
internal fun entryProgress(spec: TransferSpec, bytes: Long): RunningTransfer =
    if (spec.entryBytes > 0) {
        RunningTransfer(spec.id, spec.title, spec.bytesBefore + bytes, spec.entryBytes)
    } else {
        RunningTransfer(spec.id, spec.title, bytes, spec.expectedBytes)
    }

/**
 * The buttons tapped while no app listened, kept in the app's private
 * preferences: the process usually ends right after a Pause stopped its
 * last transfer, and the app must still find the entry paused. One line
 * each, `command;entryId;transferId,transferId`: ids only.
 */
object KeptActions {
    private const val MAX = 16

    fun add(kept: String?, command: QueueCommand, entryId: String?, transferIds: List<String>): String {
        val lines = lines(kept)
        if (lines.size >= MAX) return lines.joinToString("\n")
        return (lines + "${command.wire};${entryId ?: ""};${transferIds.joinToString(",")}").joinToString("\n")
    }

    /** What Dart reads (`takeQueueActions`), oldest first. */
    fun read(kept: String?): List<Map<String, Any?>> = lines(kept).mapNotNull { line ->
        val parts = line.split(';')
        if (parts.size != 3 || QueueCommand.values().none { it.wire == parts[0] }) return@mapNotNull null
        mapOf(
            "action" to parts[0],
            "entryId" to parts[1].takeIf { TransferIds.isEntryId(it) },
            "ids" to parts[2].split(',').filter { splitId(it) != null },
        )
    }

    private fun lines(kept: String?) = kept?.split('\n')?.filter { it.isNotEmpty() } ?: emptyList()
}

/** Transfer ids are `<entryId>/<ordinal>` ([splitId]); entry ids alone are checked here. */
object TransferIds {
    private val entry = Regex("^[A-Za-z0-9_-]{1,${NativeTransferLimits.MAX_ENTRY_ID_LENGTH}}$")

    fun isEntryId(text: String): Boolean = entry.matches(text)

    fun entryOf(transferId: String): String? = splitId(transferId)?.first
}

/** What a notification button asks for. [wire] is the name Dart reads. */
enum class QueueCommand(val wire: String) {
    PAUSE("pause"),
    RESUME("resume"),
    CONFIRM_CANCEL("confirmCancel"),
    ;

    /** The intent action of the button. */
    val intentAction: String get() = ACTION_PREFIX + name

    companion object {
        const val ACTION_PREFIX = "me.nafiulis.golpo.downloads.QUEUE_"

        /** The command of an intent action; null for anything else. */
        fun fromIntentAction(action: String?): QueueCommand? =
            values().firstOrNull { it.intentAction == action }
    }
}

/** One button: its command, its label and whether it opens the app (Cancel, which asks first). */
data class NotificationAction(val command: QueueCommand, val label: String, val opensApp: Boolean)

/** What the notification shows; [QueueNotifications] turns it into a `Notification`. */
data class NotificationContent(
    val title: String,
    val text: String,
    /** No progress bar at all (minimal, or paused). */
    val showProgress: Boolean,
    val progress: Int,
    val indeterminate: Boolean,
    val actions: List<NotificationAction>,
    /** The notification id: the foreground one while transfers run, the paused one otherwise. */
    val id: Int,
    val ongoing: Boolean,
    /** The notification as one sentence for a screen reader (the ticker TalkBack announces when it first appears). */
    val spoken: String = "",
)

object QueueNotificationContent {
    /** The foreground service's notification id (shared by every transfer worker). */
    const val ACTIVE_ID = 3160

    /**
     * The paused summary's id: WorkManager removes [ACTIVE_ID] when the last
     * foreground worker stops, which would race with the "Resume" post.
     */
    const val PAUSED_ID = 3161

    const val MINIMAL_TITLE = "Golpo"
    const val MINIMAL_TEXT = "Downloading in the background"
    const val DEFAULT_TITLE = "Downloading"
    const val LIMITED_TEXT = "Continues when Android allows"

    /**
     * The content of [summary]. With the "Download progress" switch off it
     * is the minimal notification Android requires of a foreground service
     * (no title, no progress, no button: spec "Android foreground
     * requirement"). [dartAttached] says whether the app's Dart side is
     * there to resume: without it "Resume" opens the app (the request of a
     * transfer paused while away is gone, only the app can start it again).
     */
    fun build(summary: QueueSummary, dartAttached: Boolean): NotificationContent {
        if (!summary.progressOn) {
            return NotificationContent(
                title = MINIMAL_TITLE,
                text = MINIMAL_TEXT,
                showProgress = false,
                progress = 0,
                indeterminate = false,
                actions = emptyList(),
                id = ACTIVE_ID,
                ongoing = true,
            )
        }
        val cleanTitle = NotificationText.safe(summary.title, "")
        val title = cleanTitle.ifEmpty { DEFAULT_TITLE }
        val text = NotificationText.safe(
            listOf(summary.text, if (summary.limited) LIMITED_TEXT else "").filter { it.isNotBlank() }.joinToString(" · "),
            "",
        )
        // A button's text is what a screen reader says for it, so it names the
        // title it acts on ("Pause Dracula"); with no title it is the bare verb.
        val named = if (cleanTitle.isEmpty()) "" else " " + NotificationText.buttonTitle(cleanTitle)
        val cancel = NotificationAction(QueueCommand.CONFIRM_CANCEL, "Cancel$named", opensApp = true)
        if (summary.paused) {
            return NotificationContent(
                title = title,
                text = text.ifEmpty { "Paused" },
                showProgress = false,
                progress = summary.percent ?: 0,
                indeterminate = false,
                actions = listOf(NotificationAction(QueueCommand.RESUME, "Resume$named", opensApp = !dartAttached), cancel),
                id = PAUSED_ID,
                ongoing = false,
                spoken = summary.spoken.ifEmpty { "Paused $title" },
            )
        }
        return NotificationContent(
            title = title,
            text = text,
            showProgress = true,
            progress = summary.percent ?: 0,
            indeterminate = summary.percent == null,
            actions = listOf(NotificationAction(QueueCommand.PAUSE, "Pause$named", opensApp = false), cancel),
            id = ACTIVE_ID,
            ongoing = true,
            spoken = summary.spoken.ifEmpty { listOf("Downloading $title", text).filter { it.isNotBlank() }.joinToString(", ") },
        )
    }
}

/** Notification text: titles and counts only. */
object NotificationText {
    const val MAX_LENGTH = NativeTransferLimits.TITLE_MAX_LENGTH
    private const val MAX_WORD = 201

    // A word that is, or holds, a link: a scheme, `www.`, a query, or a
    // `name=value` pair (a token in any form).
    private val linkLike = Regex("(?i)\\S*(?:[a-z][a-z0-9+.-]*://|www\\.|[?&#]\\S*=|\\b(?:token|key|apikey|api_key|auth\\w*|sig\\w*|bearer)\\s*[=:])\\S*")
    // An e-mail, a host name (a well-known top-level name, or a port or path), an IPv4 address and a
    // file path. The Dart side's rule (`OutsideAppText`) has the same patterns.
    private val addressLike = Regex(
        "(?i)\\S+@\\S+\\.\\S+|" +
            "\\S*\\b(?:[a-z0-9-]+\\.)+(?:com|net|org|io|app|dev|info|biz|co|me|tv|xyz|ru|cn|uk|de|fr|nl|eu|st|ws|tk|pw|su|ai|gg|vip|pro|club|fun|live|space|store|shop|tech|win|work|world|zone|jp|br|au|ca|es|pl|se|ch|cz|" +
            "us|cc|to|ly|site|online|top|cloud|link|click|download|stream)\\b\\S*|" +
            "\\S*\\b(?:[a-z0-9-]+\\.)+[a-z]{2,}(?::\\d{2,5}|/)\\S*|" +
            "\\S*\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b\\S*|" +
            "(?:^|\\s)(?:~|\\.{1,2})?/[^\\s/]+/\\S*|\\b[a-z]:\\\\\\S*",
    )

    private val control = Regex("[\\x00-\\x1F\\x7F-\\x9F]")

    // Bidi marks, overrides and isolates (`DownloadsText.plain`): removed, never a space.
    private val bidi = Regex("[\\u061C\\u200E\\u200F\\u202A-\\u202E\\u2066-\\u2069]")
    private val spaces = Regex("\\s{2,}")

    /** [text] with every link-like word removed, cut to [MAX_LENGTH]; [fallback] when nothing is left. */
    fun safe(text: String?, fallback: String, max: Int = MAX_LENGTH): String {
        if (text == null) return fallback
        // Word by word, each cut to MAX_WORD: the patterns back-track, and a 5000-letter "word" must not stall the notification.
        val words = text.replace(control, " ").replace(bidi, "").split(' ').filter { it.isNotEmpty() }
            .map { it.take(MAX_WORD) }
            .filterNot { linkLike.containsMatchIn(it) || addressLike.containsMatchIn(it) }
        val out = words.joinToString(" ").replace(spaces, " ").trim()
        if (out.isEmpty()) return fallback
        return if (out.length <= max) out else out.take(max - 1).trimEnd() + "…"
    }

    /** The longest title inside a button's text ("Pause Dracula"). */
    const val MAX_BUTTON_TITLE = 24

    /** [title] cut for a button's text. */
    fun buttonTitle(title: String): String =
        if (title.length <= MAX_BUTTON_TITLE) title else title.take(MAX_BUTTON_TITLE - 1).trimEnd() + "…"

    /** The longest sentence a screen reader gets. */
    const val MAX_SPOKEN = 400
}

/** The app's Dart side, as the notification's buttons reach it. */
interface DartQueueLink {
    /** A Dart listener is attached to the queue event channel now. */
    val attached: Boolean

    /** Sends [command] (with the entry it is for) to the listening Dart side. */
    fun send(command: QueueCommand, entryId: String?)

    /** Keeps [command] until the Dart side asks for it (`takeQueueActions`). */
    fun keep(command: QueueCommand, entryId: String?, transferIds: List<String> = emptyList())
}

/** The engine's own control path, for when no Dart side is there. */
interface QueueEngine {
    /** Pauses every entry with transfers, running or waiting (part files kept); returns one transfer id of each. */
    fun pauseAllRunning(): List<String>
}

/** What a notification button does. */
class QueueActionRouter(private val dart: DartQueueLink, private val engine: QueueEngine) {
    /**
     * With the Dart side attached every command goes to it: it owns the
     * queue and acts through the same path as the Downloads tab (so the
     * database and the engine agree). Without it, Pause pauses every
     * entry here, with all its files, and keeps their ids, so the app pauses those
     * entries when it next starts instead of resuming them; Resume and
     * Cancel are kept for the app (both buttons open it in that case).
     * Returns what was done, for the log.
     */
    fun handle(command: QueueCommand, entryId: String?): String {
        if (dart.attached) {
            dart.send(command, entryId)
            return "sent to the app"
        }
        return when (command) {
            QueueCommand.PAUSE -> {
                val ids = engine.pauseAllRunning()
                dart.keep(command, entryId, ids)
                "paused ${ids.size} transfer(s) without the app"
            }
            QueueCommand.RESUME, QueueCommand.CONFIRM_CANCEL -> {
                dart.keep(command, entryId)
                "kept for the app"
            }
        }
    }
}

/** Where the time-limit flag is kept (SharedPreferences in the app, a map in tests). */
interface FlagStore {
    fun getLong(key: String): Long?
    fun putLong(key: String, value: Long?)
}

/**
 * The Android 15 `dataSync` time limit (6 hours a day). When it is used up
 * the system calls `Service.onTimeout`; WorkManager's foreground service
 * then stops its workers with `STOP_REASON_FOREGROUND_SERVICE_TIMEOUT` and
 * stops itself within the allowed window, and the work is scheduled again
 * (its stored request and part file are kept, as for any stop by the
 * system). Until the user opens the app, a second `dataSync` foreground
 * service is not allowed: starting one would fail (and a
 * `startForegroundService` that never reaches `startForeground` crashes the
 * app), so while [exhausted] the workers run as plain work and never ask
 * for the foreground. Opening the app ([onForegrounded]) clears it. Kept in
 * [store] because WorkManager may run the next attempt in a new process.
 */
class ForegroundTimeLimit(private val store: FlagStore, private val now: () -> Long) {
    val exhausted: Boolean get() = store.getLong(KEY) != null

    fun mayPromote(): Boolean = !exhausted

    /**
     * A worker stopped with [stopReason]; true when it was the foreground
     * time limit (then [exhausted] is set). Any other reason changes nothing.
     */
    fun onWorkStopped(stopReason: Int): Boolean {
        if (stopReason != STOP_REASON_FOREGROUND_SERVICE_TIMEOUT) return false
        if (!exhausted) store.putLong(KEY, now())
        return true
    }

    /** The app came to the foreground: Android gives the time back. */
    fun onForegrounded() {
        store.putLong(KEY, null)
    }

    companion object {
        /** `WorkInfo.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT` (WorkManager 2.10 and later). */
        const val STOP_REASON_FOREGROUND_SERVICE_TIMEOUT = -128
        const val KEY = "foreground_time_limit_since"
    }
}

/**
 * What the transfer worker does when the system stops it, with the
 * service abstracted ([StopEffects]): the request and part file stay in
 * every case (WorkManager runs the work again and it resumes from the part
 * file); on the time limit the Dart side is also told, so the queue shows
 * a truthful state, and the summary says so.
 */
class WorkStopHandler(private val limit: ForegroundTimeLimit, private val effects: StopEffects) {
    fun onStopped(transferId: String, stopReason: Int) {
        if (!limit.onWorkStopped(stopReason)) return
        effects.tellDart(transferId)
        effects.refreshSummary()
    }
}

interface StopEffects {
    fun tellDart(transferId: String)
    fun refreshSummary()
}
