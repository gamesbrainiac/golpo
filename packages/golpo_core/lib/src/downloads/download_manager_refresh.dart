// The manager's side of descriptor refresh (task 3.10; design D10), kept in
// its own part so the manager file changes little.
//
// * Before a file starts, an entry whose descriptor is due
//   (`DescriptorRefresher.isDue`) refreshes first; the entry stays active
//   and keeps its slot, the file stays pending.
// * A 401, 403 or 410 keeps the part file and validators, gives back the
//   attempt the start counted (refreshes and transfer retries are counted
//   apart) and refreshes. If the link of a refresh accepted for that very
//   file is refused again before any byte arrived, the file fails with
//   `link-rejected` ("refreshes once and retries").
// * The plugin call runs outside the lane; its result comes back through
//   the lane and is dropped unless the same refresh is still the entry's
//   work (a pause, cancel, policy hold or dispose forgets it and abandons
//   the call).
// * Files handed over ahead (task 3.46) hold links of the old descriptor and
//   may be written to while a refresh deletes their part files, so they are
//   stopped before every refresh and handed over again after it.
// * An accepted refresh that moves a file with partial bytes to another
//   registrable domain (add-librivox-debrid design D3) resets that file to
//   byte 0 with no validators and deletes its part file before the next
//   start, so every engine (Dart or native) gets a from-zero request.
part of 'download_manager.dart';

/// A descriptor refresh running for an entry.
final class _Refreshing extends _Work {
  _Refreshing(super.entryId);
}

extension _DescriptorRefresh on DownloadManager {
  /// Starts a refresh instead of the transfer when the entry's descriptor is
  /// due; [entryPatch] (the entry's own start move) is written first. True
  /// when the transfer now waits for the refresh.
  Future<bool> _refreshBeforeStart(
    DownloadEntry entry,
    DownloadEntryPatch? entryPatch,
  ) async {
    final refresher = _refresher;
    final descriptor = _descriptors[entry.id];
    if (refresher == null || descriptor == null) return false;
    if (!refresher.isDue(entry.id, descriptor, _clock.now())) return false;
    final record = entryPatch == null
        ? await _store.find(entry.id)
        : await _store.update(entry.id, entry: entryPatch);
    if (record == null) return true;
    await _stopTransfers(entry.id, null);
    _beginRefresh(record, descriptor);
    return true;
  }

  /// [transfer] was refused (401, 403, 410). True when a refresh took over;
  /// false when the caller fails the file as usual.
  Future<bool> _onLinkRejected(_Transfer transfer) async {
    final refresher = _refresher;
    final descriptor = _descriptors[transfer.entryId];
    if (refresher == null || descriptor == null) return false;
    final mark = refresher.acceptedMark(transfer.entryId);
    if (mark != null &&
        mark.ordinal == transfer.ordinal &&
        transfer.bytesDone <= mark.bytes) {
      return false;
    }
    final record = await _store.find(transfer.entryId);
    if (record == null) return false;
    final file = record.files.firstWhere((f) => f.ordinal == transfer.ordinal);
    final interrupted = DownloadManager._fileMove(
      file.state,
      FileEvent.interrupt,
    );
    final updated = await _store.update(
      transfer.entryId,
      files: [
        DownloadFilePatch(
          transfer.ordinal,
          state: interrupted.state,
          bytesDone: transfer.bytesDone,
          attempts: file.attempts > 0 ? file.attempts - 1 : null,
          etag: Patch.set(transfer.etag),
          lastModified: Patch.set(transfer.lastModified),
        ),
      ],
    );
    _forget(transfer.entryId);
    await _stopTransfers(transfer.entryId, null);
    refresher.markStale(transfer.entryId);
    _beginRefresh(updated, descriptor);
    return true;
  }

  void _beginRefresh(DownloadRecord record, DownloadDescriptor current) {
    final refresher = _refresher!;
    final entryId = record.entry.id;
    final work = _Refreshing(entryId);
    _work[entryId] = work;
    final connectivity = _connectivity;
    _launch(() async {
      final outcome = await refresher.refresh(
        record,
        current,
        offline: connectivity == null
            ? null
            : () => connectivity.kind == NetworkKind.offline,
      );
      if (_closed) return;
      await _serial(() => _onRefreshed(work, outcome));
    });
  }

  Future<void> _onRefreshed(_Refreshing work, RefreshOutcome outcome) async {
    if (_work[work.entryId] != work) return;
    _work.remove(work.entryId);
    final record = await _store.find(work.entryId);
    if (record == null || record.entry.state != DownloadEntryState.active) {
      return;
    }
    switch (outcome) {
      case RefreshAccepted(:final descriptor, :final restartFromZero):
        _descriptors[work.entryId] = descriptor;
        await _restartFromZero(record, restartFromZero);
        await _advance(record.entry);
      case RefreshNeedsAttention(:final attention):
        await _needAttention(
          work.entryId,
          record.entry.state,
          attention.code,
          fix: attention.fix,
        );
      case RefreshWaitOffline():
        await _hold(record.entry, WaitingReason.network);
      case RefreshDropped():
        // Only an abandoned refresh is dropped, and abandoning forgets the
        // work first; kept for completeness.
        return;
    }
    await _fill();
  }

  /// Discards the partial bytes and validators of the [ordinals] of
  /// [record] that still need bytes: the rows first (byte 0, no ETag or
  /// Last-Modified), then the part files, as `retry` does. A file that is
  /// complete, or got all its bytes meanwhile, is left alone.
  Future<void> _restartFromZero(
    DownloadRecord record,
    Set<int> ordinals,
  ) async {
    if (ordinals.isEmpty) return;
    final restart = [
      for (final f in record.files)
        if (ordinals.contains(f.ordinal) &&
            (f.state == DownloadFileState.pending ||
                f.state == DownloadFileState.transferring))
          f.ordinal,
    ];
    if (restart.isEmpty) return;
    await _store.update(
      record.entry.id,
      files: [
        for (final ordinal in restart)
          DownloadFilePatch(
            ordinal,
            bytesDone: 0,
            etag: const Patch.set(null),
            lastModified: const Patch.set(null),
          ),
      ],
    );
    for (final ordinal in restart) {
      await _files.deleteFile(_paths.partFile(record.entry.id, ordinal));
    }
  }

  void _abandonRefresh(String entryId) {
    try {
      _refresher?.abandon(entryId);
    } on Object {
      // Best effort; the result is dropped anyway.
    }
  }
}
