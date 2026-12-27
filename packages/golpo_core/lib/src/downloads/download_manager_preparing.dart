// The manager's side of preparing downloads (add-librivox-debrid task 7.4;
// design D15), kept in its own part so the manager file changes little.
//
// A preparing entry is a queue row in state `preparing` with no files. Every
// call here runs in the lane (so it never overlaps an enqueue or a cancel)
// and ends with a change notification, which is what the Downloads tab and
// the download step wait for. Nothing here touches the scheduler, the
// reconciler, the storage checks or the engine: an entry without files is
// invisible to them (they act on `queued`, `waiting`, `active` and
// `paused`), and the one place that fills slots, `_fill`, only runs after
// an attach.
part of 'download_manager.dart';

/// The preparing-entry calls of [DownloadManager].
extension DownloadManagerPreparing on DownloadManager {
  /// Every entry in state `preparing`, oldest first.
  Future<List<PreparingEntry>> preparingEntries() async => [
    for (final e in await _store.queue(states: {DownloadEntryState.preparing}))
      PreparingEntry.of(e),
  ];

  /// The open entry of a title that has no files yet (preparing, or stopped
  /// while preparing), or, when the title's open entry has files, that
  /// entry (so a caller can tell the title is already queued). Null when the
  /// title has no open entry.
  Future<PreparingEntry?> openEntryOf(String pluginId, String itemId) async {
    final open = await _store.findOpenByTitle(pluginId, itemId);
    if (open.isEmpty) return null;
    return PreparingEntry.of(
      open.first,
      hasFiles: (await _store.files(open.first.id)).isNotEmpty,
    );
  }

  /// Creates the preparing entry of a title after its first still-preparing
  /// answer, with the kept [detail] and `enqueued_at` [at]. When the title
  /// already has an open entry, that one is returned and nothing is
  /// created (no duplicate).
  Future<PreparingEntry> beginPreparing({
    required String pluginId,
    required String itemId,
    required String title,
    String? author,
    PreparingDetail? detail,
    Uri? coverUrl,
    DateTime? at,
  }) {
    if (_closed) throw StateError('DownloadManager is disposed');
    return _serial(() async {
      final open = await _store.findOpenByTitle(pluginId, itemId);
      if (open.isNotEmpty) {
        return PreparingEntry.of(
          open.first,
          hasFiles: (await _store.files(open.first.id)).isNotEmpty,
        );
      }
      final entry = await _store.createPreparing(
        id: _newId(),
        bookId: _newId(),
        pluginId: pluginId,
        itemId: itemId,
        title: title,
        author: author,
        metadataJson: PreparingMetadata.encode(
          detail,
          coverUrl: coverUrl,
          figureSince: at ?? _clock.now(),
        ),
        at: at,
      );
      return PreparingEntry.of(entry);
    });
  }

  /// Keeps [detail] as the last detail of the preparing entry [entryId],
  /// with [figureSince], since when its percent is the same.
  /// False when the entry is gone or no longer preparing (cancelled, failed,
  /// attached): the caller stops asking.
  Future<bool> updatePreparing(
    String entryId,
    PreparingDetail? detail, {
    DateTime? figureSince,
  }) {
    if (_closed) return Future.value(false);
    return _serial(() async {
      final record = await _store.find(entryId);
      if (record == null ||
          record.entry.state != DownloadEntryState.preparing) {
        return false;
      }
      // The detail only: whatever else the entry carries (the cover address)
      // stays.
      final json = PreparingMetadata.replaceDetail(
        record.entry.metadataJson,
        detail,
        figureSince: figureSince,
      );
      if (json != record.entry.metadataJson) {
        await _store.update(
          entryId,
          entry: DownloadEntryPatch(metadataJson: Patch.set(json)),
        );
      }
      return true;
    });
  }

  /// Attaches the accepted descriptor of [request] to the preparing entry
  /// [entryId]: same id, same book id, files `pending`, state `queued`, in
  /// one store transaction; then the scheduler fills. A descriptor over the
  /// limits removes the entry (nothing stays) and answers
  /// [EnqueueRejected]. Null when the entry is gone or no longer preparing.
  Future<EnqueueOutcome?> attachPreparing(
    String entryId,
    DownloadRequest request,
  ) {
    if (_closed) throw StateError('DownloadManager is disposed');
    final violation = checkDownloadDescriptor(
      request.descriptor,
      kind: request.kind,
    );
    return _serial(() async {
      final record = await _store.find(entryId);
      if (record == null ||
          record.entry.state != DownloadEntryState.preparing) {
        return null;
      }
      if (violation != null) {
        await _store.delete(entryId);
        return EnqueueRejected(violation);
      }
      final descriptor = request.descriptor;
      final attached = await _store.attachPreparing(
        entryId,
        encryptionScheme: descriptor.contentKey?.scheme.wireName,
        metadataJson: request.metadataJson,
        files: [
          for (final f in descriptor.files)
            NewDownloadFile(
              sizeBytes: f.sizeBytes,
              mimeType: f.mimeType,
              sha256: f.sha256,
            ),
        ],
      );
      _descriptors[entryId] = descriptor;
      await _fill();
      return EnqueueAccepted(attached);
    });
  }

  /// Moves the preparing entry [entryId] to needs attention with [reason]
  /// and [fix] (the 30 minute cap, or a failure). False when it is not
  /// preparing any more.
  Future<bool> failPreparing(
    String entryId, {
    required String reason,
    required String fix,
  }) {
    if (_closed) return Future.value(false);
    return _serial(() async {
      final record = await _store.find(entryId);
      if (record == null ||
          record.entry.state != DownloadEntryState.preparing) {
        return false;
      }
      final moved = DownloadManager._entryMove(
        record.entry.state,
        EntryEvent.needAttention,
        reason: reason,
        fix: fix,
      );
      await _store.update(entryId, entry: DownloadManager._entryPatch(moved));
      return true;
    });
  }

  /// "Try again" on an entry that stopped while preparing: back to
  /// `preparing`, with `enqueued_at` [at] (the 30 minutes start again).
  /// False when the entry is not one (it has files, or is gone).
  Future<bool> restartPreparing(String entryId, {DateTime? at}) {
    if (_closed) return Future.value(false);
    return _serial(() => _restartPreparing(entryId, at));
  }

  Future<bool> _restartPreparing(String entryId, DateTime? at) async {
    final record = await _store.find(entryId);
    if (record == null ||
        record.files.isNotEmpty ||
        record.entry.state != DownloadEntryState.needsAttention) {
      return false;
    }
    final moved = DownloadManager._entryMove(
      record.entry.state,
      EntryEvent.prepareAgain,
    );
    final patch = DownloadManager._entryPatch(moved);
    await _store.update(
      entryId,
      entry: DownloadEntryPatch(
        state: patch.state,
        stateReason: patch.stateReason,
        attentionFix: patch.attentionFix,
        enqueuedAt: at ?? _clock.now(),
      ),
    );
    return true;
  }

  /// Removes the entry [entryId] when it is preparing (or stopped while
  /// preparing): no confirmation, nothing to delete on disk. False when it
  /// has files or is gone.
  Future<bool> removePreparing(String entryId) {
    if (_closed) return Future.value(false);
    return _serial(() async {
      final record = await _store.find(entryId);
      if (record == null || record.files.isNotEmpty) return false;
      return _store.delete(entryId);
    });
  }
}
