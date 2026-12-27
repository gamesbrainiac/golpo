/// What the Downloads tab reads and does (task 3.19 of
/// add-search-and-downloads; design D15).
///
/// The tab never touches the core `DownloadManager` or store directly. It
/// reads [DownloadItem] snapshots and calls a [DownloadsController]; the
/// adapter that builds those from the manager and the store is a later wiring
/// task (see [UnwiredDownloadsController]).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo_core/golpo_core.dart';

/// The id prefix of a pending acquisition's list item.
const pendingItemIdPrefix = 'pending:';

/// Where an active entry is in its life: the transfer, the check of the
/// files, or the hand-off that adds them to the library or the book.
enum DownloadPhase { transferring, verifying, adding }

/// One title of the queue at one moment: the persisted entry plus the byte
/// counts of its files and when they were read.
final class DownloadItem {
  const DownloadItem({
    required this.entry,
    required this.bytesDone,
    required this.totalBytes,
    required this.sampledAt,
    this.sourceName,
    this.errorCode,
    this.pluginMessage,
    this.shortfall,
    this.firstFileComplete = false,
    this.filesDone = 0,
    this.pending,
    this.phase = DownloadPhase.transferring,
  });

  /// A pending acquisition as a list item ("Waiting for confirmation"). Its
  /// [entry] is a stand-in (state `waiting`, id `pending:<attempt id>`)
  /// that exists only so the list model has one shape; the row reads
  /// [pending].
  factory DownloadItem.waitingForConfirmation(
    PendingDownloadItem pending, {
    required DateTime now,
  }) => DownloadItem(
    entry: DownloadEntry(
      id: '$pendingItemIdPrefix${pending.attemptId}',
      kind: DownloadKind.audiobook,
      bookId: '',
      pluginId: pending.title.pluginId,
      itemId: pending.title.sourceId,
      title: pending.bookTitle,
      state: DownloadEntryState.waiting,
      stateReason: pending.status.name,
      queueOrder: 0,
      cellularOnce: false,
      enqueuedAt: pending.startedAt,
      updatedAt: pending.startedAt,
    ),
    bytesDone: 0,
    totalBytes: 0,
    sampledAt: now,
    sourceName: pending.pluginName,
    pending: pending,
  );

  /// Set for a pending acquisition; null for a queue entry.
  final PendingDownloadItem? pending;

  /// Which step an active entry is in (only read for text entries).
  final DownloadPhase phase;

  /// Whether this is a companion text (quiet: see `postsSurfaces`).
  bool get isText => entry.kind == DownloadKind.text;

  /// The size is unknown (a text whose descriptor gave none): the bar has no
  /// fraction and no percent is shown.
  bool get sizeUnknown => totalBytes <= 0;

  /// The format of a text entry ("EPUB"), from the entry's own metadata.
  String? get textFormatLabel {
    if (!isText) return null;
    return TextDownloadMetadata.decode(entry.metadataJson)?.format.wireName
        .toUpperCase();
  }

  /// The persisted entry (state, reason, title, kind, book id).
  final DownloadEntry entry;

  /// Bytes of all files transferred so far.
  final int bytesDone;

  /// Bytes of all files (the descriptor's sizes).
  final int totalBytes;

  /// When [bytesDone] was read, on the app clock. The rate is measured on
  /// these times, not on when the tab happens to rebuild.
  final DateTime sampledAt;

  /// The plugin's display name; the plugin id is shown when null.
  final String? sourceName;

  /// The stable error code of the failing file of a needs-attention entry.
  final String? errorCode;

  /// The raw text the plugin gave for the failure, if the host kept one. It
  /// is untrusted: the row shows it only through
  /// `DownloadsText.pluginMessage` (plain, cleaned, cut, attributed).
  final String? pluginMessage;

  /// What a storage failure needs and what is free (the core's
  /// `DownloadManager.storageShortfall`), or null when unknown.
  final StorageShortfall? shortfall;

  /// Whether the first file of the book is complete (verified and staged),
  /// so the player can start it while the rest transfers.
  final bool firstFileComplete;

  /// How many files of the entry are complete. A file boundary is where this
  /// grows: all an iOS app woken in the background may show (task 3.32).
  final int filesDone;

  /// Whether the row offers Play: an unfinished audiobook that is moving or
  /// waiting (not stopped for attention, not text, not handed over yet) with
  /// its first file complete (downloads spec, "Play while downloading").
  bool get canPlayWhileDownloading =>
      firstFileComplete &&
      entry.kind == DownloadKind.audiobook &&
      switch (entry.state) {
        DownloadEntryState.active ||
        DownloadEntryState.paused ||
        DownloadEntryState.queued ||
        DownloadEntryState.waiting => true,
        DownloadEntryState.preparing ||
        DownloadEntryState.needsAttention ||
        DownloadEntryState.finished => false,
      };

  /// The kept preparing detail (provider, progress, stage) of a download the
  /// plugin is still preparing; null for every other entry and when none was
  /// kept. Already validated by the plugin host; only for fixed sentences.
  PreparingDetail? get preparingDetail =>
      entry.state == DownloadEntryState.preparing
      ? PreparingMetadata.decode(entry.metadataJson)
      : null;

  /// Since when the percent of [preparingDetail] is the same, or null.
  DateTime? get preparingFigureSince =>
      entry.state == DownloadEntryState.preparing
      ? PreparingMetadata.decodeFigureSince(entry.metadataJson)
      : null;

  /// How long a preparing download has waited, at [sampledAt].
  Duration get waited {
    final d = sampledAt.difference(entry.enqueuedAt);
    return d.isNegative ? Duration.zero : d;
  }

  String get id => entry.id;

  /// Percent done, 0 to 100, rounded down; 0 when the total is unknown.
  int get percent {
    if (totalBytes <= 0) return 0;
    final p = bytesDone * 100 ~/ totalBytes;
    return p < 0 ? 0 : (p > 100 ? 100 : p);
  }
}

/// What the Downloads tab needs from the download manager. Every action is
/// for one entry by id; each returns when the manager has handled it. The
/// cancel confirmation is the tab's own dialog: [cancel] is called only after
/// the user confirmed.
abstract interface class DownloadsController {
  /// The queue, newest state first on listen and again on every change; a
  /// broadcast or single-subscription stream the tab listens to once.
  Stream<List<DownloadItem>> get items;

  Future<void> pause(String entryId);
  Future<void> resume(String entryId);
  Future<void> retry(String entryId);

  /// Stops the entry and deletes its partial data (already confirmed).
  Future<void> cancel(String entryId);

  /// One-time permission to use the mobile network for a Wi-Fi-only entry.
  Future<void> downloadNowOnCellular(String entryId);

  /// Removes a finished entry from the list; the book stays in the library.
  Future<void> clearFinished(String entryId);

  /// Opens the library entry of a finished audiobook.
  Future<void> openInLibrary(String bookId);

  /// The plugin's account signed in: retries every needs-attention entry of
  /// [pluginId] whose fix is sign-in (the core's
  /// `DownloadManager.resumeAfterSignIn`). Returns how many resumed.
  Future<int> resumeAfterSignIn(String pluginId);

  /// How many downloads of [pluginId] are in progress (not finished, not
  /// being added to the library). What the plugin remove dialog says.
  Future<int> inProgressCount(String pluginId);

  /// Cancels every in-progress download of [pluginId] without asking (its
  /// removal was confirmed). Returns how many were cancelled; a book
  /// already being added to the library stays and is not counted.
  Future<int> cancelAllForPlugin(String pluginId);

  /// Reads free space again and lets every entry waiting for storage apply
  /// the same rule that paused it (it goes on if it now fits). Also sends the
  /// footer a fresh figure. Used when the tab is shown, when the app returns
  /// to the foreground, on the "Try again" action and by the timer.
  Future<void> recheckStorage();

  /// The footer's figures: bytes of partial files, bytes of finished audio
  /// and free space on the device. Read-only; a new value is sent whenever
  /// the queue or the storage changes (a cancel frees its partial bytes).
  Stream<DownloadStorageSummary> get storage;
}

/// What the Downloads footer shows. All sizes are bytes.
final class DownloadStorageSummary {
  const DownloadStorageSummary({
    required this.inProgressBytes,
    required this.downloadedBytes,
    this.freeBytes,
  });

  /// No figures known yet: zero bytes and unknown free space.
  static const unknown = DownloadStorageSummary(
    inProgressBytes: 0,
    downloadedBytes: 0,
  );

  /// Bytes the partial files of unfinished entries hold.
  final int inProgressBytes;

  /// Bytes of finished downloaded books.
  final int downloadedBytes;

  /// Free space on the device, or null when the platform cannot tell.
  final int? freeBytes;
}

/// The controller until a later task wires the real manager: an empty queue
/// and actions that do nothing.
///
/// TODO(wiring): the task that constructs the `DownloadManager`, store and
/// engines must override [downloadsControllerProvider] with an adapter that
/// maps `DownloadStore.queue()` and `files()` (plus the engine's progress
/// events) to [DownloadItem]s, calls the manager's `pause`, `resume`,
/// `retry`, `cancel` and `downloadNowOnCellular`, deletes finished entries
/// from the store, and opens the library book. For the fix actions (task
/// 3.20) it must also fill `DownloadEntry.attentionFix` and `stateReason`
/// (already on the entry), set [DownloadItem.shortfall] from
/// `manager.storageShortfall(id)` for storage entries, set
/// [DownloadItem.pluginMessage] if it keeps a plugin message, forward
/// [resumeAfterSignIn] to `manager.resumeAfterSignIn`, map `cancel` to
/// the manager's cancel that also deletes partial files, and build [storage]
/// from the store (`inProgressBytes`: bytes of the partial files of entries
/// not finished; `downloadedBytes`: the library's audio of downloaded books;
/// `freeBytes`: the free-space probe, null when it cannot tell). Until then the
/// sign-in and storage buttons fall back to the plugin account launcher and
/// the Library tab.
final class UnwiredDownloadsController implements DownloadsController {
  const UnwiredDownloadsController();

  @override
  Stream<List<DownloadItem>> get items => Stream.value(const []);

  @override
  Future<void> pause(String entryId) async {}

  @override
  Future<void> resume(String entryId) async {}

  @override
  Future<void> retry(String entryId) async {}

  @override
  Future<void> cancel(String entryId) async {}

  @override
  Future<int> inProgressCount(String pluginId) async => 0;

  @override
  Future<int> cancelAllForPlugin(String pluginId) async => 0;

  @override
  Future<void> downloadNowOnCellular(String entryId) async {}

  @override
  Future<void> clearFinished(String entryId) async {}

  @override
  Future<void> openInLibrary(String bookId) async {}

  @override
  Future<int> resumeAfterSignIn(String pluginId) async => 0;

  @override
  Future<void> recheckStorage() async {}

  @override
  Stream<DownloadStorageSummary> get storage =>
      Stream.value(DownloadStorageSummary.unknown);
}

/// The controller of the Downloads tab: the real manager's
/// ([downloadsCompositionProvider], task 3.37) once the pipeline is built,
/// [UnwiredDownloadsController] until then or when it could not be built.
/// Tests override it with a fake.
final downloadsControllerProvider = Provider<DownloadsController>(
  (ref) =>
      ref.watch(downloadsCompositionProvider).value?.controller ??
      const UnwiredDownloadsController(),
);
