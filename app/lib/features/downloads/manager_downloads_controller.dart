/// The Downloads tab over the real `DownloadManager` (task 3.37 of
/// add-search-and-downloads; design D15).
///
/// The queue is read from the store after every step of the manager's lane
/// (`DownloadManager.changes`), with the bytes of a running transfer taken
/// from the manager (`liveTransfer`, newer than the throttled store value).
/// The tab's provider throttles redraws (design D15: 2 per second).
library;

import 'dart:async';

import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

/// See the library documentation.
final class ManagerDownloadsController implements DownloadsController {
  ManagerDownloadsController({
    required DownloadManager manager,
    required this._store,
    required this._clock,
    required this._openBook,
    this._sourceName,
    this._freeSpace,
  }) : _manager = manager {
    _managerChanges = manager.changes.listen((_) {
      _poke();
      unawaited(_syncStorageTimer());
    });
  }

  final DownloadManager _manager;
  final DownloadStore _store;
  final Clock _clock;
  final void Function(String bookId) _openBook;
  final Future<String?> Function(String pluginId)? _sourceName;
  final DownloadFreeSpaceProbe? _freeSpace;
  final Map<String, String?> _names = {};
  final _changes = StreamController<void>.broadcast();
  final _notices = StreamController<String>.broadcast();
  late final StreamSubscription<void> _managerChanges;
  Timer? _storageTimer;
  bool _disposed = false;
  PendingDownloads? _pendingList;
  StreamSubscription<void>? _pendingChanges;

  /// Adds the pending acquisitions ("Waiting for confirmation") to the list,
  /// above the queue. Called once the acquisition services exist (they are
  /// built after, and need, this pipeline); a second call replaces the
  /// source.
  void attachPending(PendingDownloads pending) {
    if (identical(pending, _pendingList)) return;
    unawaited(_pendingChanges?.cancel());
    _pendingList = pending;
    _pendingChanges = pending.changes.listen((_) => _poke());
    _poke();
  }

  /// Sentences the tab shows once each (a cancel that came while the book was
  /// already being handed to the library: [DownloadsText.alreadyFinished]).
  Stream<String> get notices => _notices.stream;

  void _poke() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// The timer of task 3.41: while at least one entry waits for storage, free
  /// space is read again every [DownloadsPolicy.storageRecheckInterval]; with
  /// none waiting there is no timer.
  Future<void> _syncStorageTimer() async {
    if (_disposed) return;
    List<DownloadEntry> waiting;
    try {
      waiting = await _store.queue(states: {DownloadEntryState.waiting});
    } on Object {
      return;
    }
    if (_disposed) return;
    final any = waiting.any((e) => e.stateReason == WaitingReason.storage.code);
    if (any && _storageTimer == null) {
      _storageTimer = _clock.scheduleRepeating(
        DownloadsPolicy.storageRecheckInterval,
        () => unawaited(recheckStorage()),
      );
    } else if (!any && _storageTimer != null) {
      _storageTimer?.cancel();
      _storageTimer = null;
    }
  }

  /// Whether the storage timer is running (tests).
  bool get storageTimerRunning => _storageTimer != null;

  @override
  Future<void> recheckStorage() async {
    if (_disposed) return;
    await _manager.recheckStorage();
    // The footer figure is read afresh by every new snapshot.
    _poke();
  }

  /// Stops listening to the manager.
  void dispose() {
    _disposed = true;
    _storageTimer?.cancel();
    _storageTimer = null;
    unawaited(_managerChanges.cancel());
    unawaited(_pendingChanges?.cancel());
    unawaited(_changes.close());
    unawaited(_notices.close());
  }

  @override
  Stream<List<DownloadItem>> get items => Stream.multi((out) {
    var running = false;
    var dirty = false;
    var closed = false;
    Future<void> pump() async {
      if (running) {
        dirty = true;
        return;
      }
      running = true;
      do {
        dirty = false;
        List<DownloadItem> items;
        try {
          items = await snapshot();
        } on Object {
          // A store that cannot be read shows as an empty tab.
          items = const [];
        }
        if (!closed) out.add(items);
      } while (dirty && !closed);
      running = false;
    }

    final sub = _changes.stream.listen((_) => unawaited(pump()));
    unawaited(pump());
    out.onCancel = () {
      closed = true;
      return sub.cancel();
    };
  });

  /// The queue as the tab shows it, in queue order.
  Future<List<DownloadItem>> snapshot() async {
    final entries = await _store.queue();
    final out = <DownloadItem>[];
    // Pending acquisitions first, oldest first. A title that is also in the
    // queue (the hand-off just queued it) shows once, as its queue row.
    final queued = {for (final e in entries) '${e.pluginId}\u0000${e.itemId}'};
    List<PendingDownloadItem> waiting;
    try {
      waiting = await _pendingList?.list() ?? const [];
    } on Object {
      waiting = const [];
    }
    for (final p in waiting) {
      if (queued.contains('${p.title.pluginId}\u0000${p.title.sourceId}')) {
        continue;
      }
      out.add(DownloadItem.waitingForConfirmation(p, now: _clock.now()));
    }
    for (final entry in entries) {
      final files = await _store.files(entry.id);
      final live = _manager.liveTransfer(entry.id);
      var done = 0;
      var total = 0;
      String? errorCode;
      var firstComplete = false;
      var filesDone = 0;
      var checking = false;
      var transferring = false;
      for (final f in files) {
        if (f.ordinal == 0 && f.state == DownloadFileState.complete) {
          firstComplete = true;
        }
        if (f.state == DownloadFileState.downloaded ||
            f.state == DownloadFileState.verifying ||
            f.state == DownloadFileState.decrypting) {
          checking = true;
        } else if (f.state != DownloadFileState.complete) {
          transferring = true;
        }
        if (f.state == DownloadFileState.complete) filesDone++;
        total += f.sizeBytes;
        done += switch (f.state) {
          DownloadFileState.downloaded ||
          DownloadFileState.verifying ||
          DownloadFileState.decrypting ||
          DownloadFileState.complete => f.sizeBytes,
          _ =>
            live != null && live.ordinal == f.ordinal
                ? live.bytesDone
                : f.bytesDone,
        };
        if (f.state == DownloadFileState.failed) errorCode ??= f.errorCode;
      }
      final storageWait =
          entry.state == DownloadEntryState.waiting &&
          entry.stateReason == WaitingReason.storage.code;
      out.add(
        DownloadItem(
          entry: entry,
          bytesDone: done,
          totalBytes: total,
          sampledAt: _clock.now(),
          sourceName: await _nameOf(entry.pluginId),
          errorCode: errorCode,
          firstFileComplete: firstComplete,
          filesDone: filesDone,
          phase: transferring || files.isEmpty
              ? DownloadPhase.transferring
              : checking
              ? DownloadPhase.verifying
              : DownloadPhase.adding,
          shortfall: storageWait
              ? await _manager.storageShortfall(entry.id)
              : null,
        ),
      );
    }
    return out;
  }

  Future<String?> _nameOf(String pluginId) async {
    if (_names.containsKey(pluginId)) return _names[pluginId];
    String? name;
    try {
      name = await _sourceName?.call(pluginId);
    } on Object {
      name = null;
    }
    return _names[pluginId] = name;
  }

  @override
  Future<void> pause(String entryId) => _manager.pause(entryId);

  @override
  Future<void> resume(String entryId) => _manager.resume(entryId);

  @override
  Future<void> retry(String entryId) => _manager.retry(entryId);

  /// Already confirmed by the tab; the manager's own confirmation hook
  /// answers yes, so the user is never asked twice.
  @override
  Future<void> cancel(String entryId) async {
    final outcome = await _manager.cancel(entryId);
    if (outcome is ControlAlreadyFinished && !_notices.isClosed) {
      _notices.add(DownloadsText.alreadyFinished);
    }
  }

  @override
  Future<int> inProgressCount(String pluginId) =>
      _manager.inProgressCountFor(pluginId);

  /// The removal of the plugin was confirmed: the manager cancels without
  /// asking. A book already being added to the library stays (not counted).
  @override
  Future<int> cancelAllForPlugin(String pluginId) async =>
      (await _manager.cancelAllFor(pluginId)).cancelled;

  @override
  Future<void> downloadNowOnCellular(String entryId) =>
      _manager.downloadNowOnCellular(entryId);

  /// Deletes a finished entry's rows; the book stays in the library and the
  /// entry's leftover folder goes at the next launch's sweep.
  @override
  Future<void> clearFinished(String entryId) async {
    final record = await _store.find(entryId);
    if (record == null || record.entry.state != DownloadEntryState.finished) {
      return;
    }
    await _store.delete(entryId);
    _poke();
  }

  @override
  Future<void> openInLibrary(String bookId) async => _openBook(bookId);

  @override
  Future<int> resumeAfterSignIn(String pluginId) =>
      _manager.resumeAfterSignIn(pluginId);

  /// Partial bytes of unfinished entries, the bytes of finished ones (the
  /// books on the Finished list) and the free-space probe's figure (null:
  /// no probe yet).
  @override
  Stream<DownloadStorageSummary> get storage => items.asyncMap((items) async {
    var partial = 0;
    var finished = 0;
    for (final i in items) {
      if (i.entry.state == DownloadEntryState.finished) {
        finished += i.totalBytes;
      } else {
        partial += i.bytesDone;
      }
    }
    int? free;
    try {
      free = await _freeSpace?.freeBytes();
    } on Object {
      free = null;
    }
    return DownloadStorageSummary(
      inProgressBytes: partial,
      downloadedBytes: finished,
      freeBytes: free,
    );
  });
}
