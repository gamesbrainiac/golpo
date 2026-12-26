/// Restart, process death and reboot recovery of the download queue
/// (add-search-and-downloads task 3.13; design D8, D9, D13, D14; downloads
/// spec "Survival of restart and process death").
///
/// [DownloadReconciler.reconcile] runs once at launch, before the scheduler
/// starts and before the orphan sweep ([DownloadManager.launch] runs the
/// three in that order). It trusts nothing that lived in memory or in a
/// temporary path: for every entry that is not finished and does not need
/// attention it compares the stored rows with the disk (the part file's
/// length is the truth, the stored byte count is advisory) and with what the
/// engine reports about transfers of an earlier process, then writes the
/// repair of each entry in ONE store transaction. The repair is idempotent:
/// running it twice, or dying in the middle and running it again, gives the
/// same rows, because every decision is a function of the rows and the disk
/// and every file-system step it takes (deleting a part file) leads to a
/// state the next run repairs the same way.
///
/// Per file:
/// * `transferring` (the transfer died with the process): back to `pending`
///   with the attempt the dead start counted given back, so the resume does
///   not count as a new attempt; unless the engine reports the transfer
///   finished natively and the part file holds every byte, then it is
///   adopted as `downloaded` (verified next). A report is acknowledged only
///   after the repair is written, so a death in between re-reports it and
///   finds the file already adopted: adoption happens exactly once.
/// * `pending` with a report of the engine that it finished and a part file
///   of the whole size: it was handed over ahead and fetched while the app
///   was not there (task 3.46); adopted as `downloaded` like the above.
/// * any other `pending`: the stored byte count becomes the part file's real length;
///   no part file means zero bytes and no validators; a part file longer
///   than the file is deleted and the file starts from zero. None of these
///   is a failure.
/// * `verifying` / `decrypting`: back to `downloaded` (the step is redone
///   from its input; the finisher accepts a staged output that is already
///   in place).
/// * a file staged under the old name `staged/<n>` is renamed to its
///   `staged/<n>.<ext>` name first (SRD-340);
/// * `downloaded` with neither a part file nor a staged file: the data is
///   gone, the file starts from zero (`FileEvent.lost`). With its staged
///   file in place, a part file next to it is a leftover and is deleted, so
///   the step is accepted as done instead of staged a second time.
/// * `complete` without its staged file while the entry still has files to
///   do: lost too, back to zero. When EVERY file is complete the entry may
///   have been handed off already (the library moves the staged files), so
///   nothing is reset: the entry goes back in line and the idempotent
///   hand-off (entry id as key) runs again. A part file left next to a
///   staged one is deleted.
/// * `failed`: untouched.
///
/// Per entry: `active` goes back to `queued` with its queue order kept;
/// `queued`, `waiting` and `paused` keep their state (the scheduler
/// re-evaluates the waiting reason, a paused entry waits for the user); a
/// stale `cellular_once` mirror is cleared (the one-off override ends with
/// the process). `needsAttention` and `finished` entries are not touched.
/// Attempt counters are never increased here. Keys are never deleted here.
library;

import '../../library/db/tables.dart'
    show DownloadEntryState, DownloadFileState;
import '../../library/import/import_file_system.dart';
import 'download_cleanup.dart';
import 'download_file_remover.dart';
import 'download_manager.dart' show DownloadPaths, unknownSizeAllowed;
import 'download_models.dart';
import 'download_state_machine.dart';
import 'download_store.dart';

/// What an engine knows, after a relaunch, about a transfer an earlier
/// process started.
sealed class RecoveredTransfer {
  const RecoveredTransfer(this.entryId, this.ordinal);

  final String entryId;
  final int ordinal;

  /// The transfer id (`TransferRequest.id`).
  String get id => '$entryId/$ordinal';
}

/// The engine finished the transfer while the app was not running (iOS
/// background session, Android work): [bytes] are in the part file.
final class RecoveredFinished extends RecoveredTransfer {
  const RecoveredFinished(super.entryId, super.ordinal, {required this.bytes});

  final int bytes;
}

/// The engine is still running the transfer it was given by an earlier
/// process.
final class RecoveredRunning extends RecoveredTransfer {
  const RecoveredRunning(super.entryId, super.ordinal);
}

/// The relaunch side of a native engine (tasks 3.16 and 3.17). The Dart
/// engine has none: its transfers die with the process.
abstract interface class TransferRecoverySource {
  /// Every transfer of an earlier process the engine still holds, until it
  /// is acknowledged.
  Future<List<RecoveredTransfer>> recoveredTransfers();

  /// The reconciler has recorded [id]: the engine forgets it. A transfer
  /// still running is stopped first, keeping its part file (the manager
  /// resumes it from the part file's length). Unknown ids are ignored.
  Future<void> acknowledge(String id);
}

/// What a [DownloadReconciler.reconcile] run changed, as `<entryId>` or
/// `<entryId>/<ordinal>` ids.
final class ReconcileReport {
  const ReconcileReport({
    this.requeued = const [],
    this.resumed = const [],
    this.restarted = const [],
    this.adopted = const [],
    this.redone = const [],
  });

  /// Entries that were `active` and went back in line.
  final List<String> requeued;

  /// Files whose transfer continues from the part file (its length is now
  /// the stored byte count).
  final List<String> resumed;

  /// Files that start again from zero (part file missing, too long, or the
  /// data gone).
  final List<String> restarted;

  /// Files a native engine finished while the app was not running.
  final List<String> adopted;

  /// Files whose verification or decryption is redone.
  final List<String> redone;
}

/// Brings the stored queue back in line with the disk and the engine at
/// launch. See the library comment.
final class DownloadReconciler {
  /// [fileSystem] is read for part and staged files; `recovery` is the
  /// engine's report of transfers of an earlier process (none for the Dart
  /// engine). Deletions go through
  /// [fileRemover] (default: the guarded [DownloadCleanup] over
  /// [fileSystem], so nothing outside the downloads root is touched).
  DownloadReconciler({
    required this._store,
    required DownloadPaths paths,
    required ImportFileSystem fileSystem,
    DownloadFileRemover? fileRemover,
    this._recovery,
  }) : _paths = paths,
       _fs = fileSystem,
       _remover = fileRemover ?? DownloadCleanup(fileSystem, paths);

  final DownloadStore _store;
  final DownloadPaths _paths;
  final ImportFileSystem _fs;
  final DownloadFileRemover _remover;
  final TransferRecoverySource? _recovery;

  /// Repairs every entry that is not finished and does not need attention,
  /// one transaction each; entries [isBusy] names (work of this process
  /// already in flight) are skipped. Safe to run again at any point.
  Future<ReconcileReport> reconcile({
    bool Function(String entryId)? isBusy,
  }) async {
    final requeued = <String>[];
    final resumed = <String>[];
    final restarted = <String>[];
    final adopted = <String>[];
    final redone = <String>[];

    final reports = await _recovery?.recoveredTransfers() ?? const [];
    final finished = <String, RecoveredFinished>{};
    for (final r in reports) {
      switch (r) {
        case RecoveredRunning():
          // Stopped before the part file is measured, so it cannot grow
          // under the repair.
          await _recovery!.acknowledge(r.id);
        case RecoveredFinished():
          finished[r.id] = r;
      }
    }

    // Every unfinished entry, also one that needs attention (its retry hands
    // the staged files over without a reconcile in between).
    for (final entry in await _store.queue(
      states: {
        DownloadEntryState.queued,
        DownloadEntryState.waiting,
        DownloadEntryState.active,
        DownloadEntryState.paused,
        DownloadEntryState.needsAttention,
      },
    )) {
      if (isBusy?.call(entry.id) ?? false) continue;
      for (final file in await _store.files(entry.id)) {
        final staged = _paths.stagedFileOf(entry, file);
        if (staged != null) {
          await _adoptLegacyStaged(entry.id, file.ordinal, staged);
        }
      }
    }

    final entries = await _store.queue(
      states: {
        DownloadEntryState.queued,
        DownloadEntryState.waiting,
        DownloadEntryState.active,
        DownloadEntryState.paused,
      },
    );
    for (final entry in entries) {
      if (isBusy?.call(entry.id) ?? false) continue;
      final files = await _store.files(entry.id);
      final allComplete = files.every(
        (f) => f.state == DownloadFileState.complete,
      );
      final patches = <DownloadFilePatch>[];
      for (final file in files) {
        final id = '${entry.id}/${file.ordinal}';
        final part = _paths.partFile(entry.id, file.ordinal);
        final staged = _paths.stagedFileOf(entry, file);
        final partLength = await _length(part);
        var state = file.state;
        var attempts = file.attempts;

        final report = finished[id];
        // Handed over ahead (task 3.46): the engine began it by itself, so
        // the row never left `pending`. Every byte must be there; a report
        // for bytes since deleted changes nothing.
        if (state == DownloadFileState.pending &&
            report != null &&
            file.sizeBytes > 0 &&
            partLength == file.sizeBytes) {
          patches.add(
            DownloadFilePatch(
              file.ordinal,
              state: _move(
                _move(state, FileEvent.begin),
                FileEvent.transferred,
              ),
              bytesDone: file.sizeBytes,
            ),
          );
          adopted.add(id);
          continue;
        }
        if (state == DownloadFileState.transferring) {
          final unknownSize = unknownSizeAllowed(
            entry,
            files.length,
            file.sizeBytes,
          );
          if (report != null &&
              (unknownSize
                  ? (partLength ?? 0) > 0
                  : partLength == file.sizeBytes)) {
            patches.add(
              DownloadFilePatch(
                file.ordinal,
                state: _move(state, FileEvent.transferred),
                bytesDone: unknownSize ? partLength : file.sizeBytes,
                sizeBytes: unknownSize ? partLength : null,
              ),
            );
            adopted.add(id);
            continue;
          }
          state = _move(state, FileEvent.recover);
          // The dead start counted an attempt; the resume counts it again.
          if (attempts > 0) attempts--;
        }
        if (state == DownloadFileState.verifying ||
            state == DownloadFileState.decrypting) {
          state = _move(state, FileEvent.recover);
        }

        switch (state) {
          case DownloadFileState.pending:
            var bytes = partLength ?? 0;
            // An unknown size (a text) has no declared size to overrun; the
            // engine's cap applies. Anything else must stay within its size.
            if (partLength != null &&
                !unknownSizeAllowed(entry, files.length, file.sizeBytes) &&
                partLength > file.sizeBytes) {
              await _remover.deleteFile(part);
              bytes = 0;
            }
            final fresh = bytes == 0;
            final patch = DownloadFilePatch(
              file.ordinal,
              state: state == file.state ? null : state,
              bytesDone: bytes == file.bytesDone ? null : bytes,
              attempts: attempts == file.attempts ? null : attempts,
              etag: fresh && file.etag != null ? const Patch.set(null) : null,
              lastModified: fresh && file.lastModified != null
                  ? const Patch.set(null)
                  : null,
            );
            if (_changes(patch)) patches.add(patch);
            final wasTransferring = file.state != state;
            if (fresh && (file.bytesDone > 0 || partLength != null)) {
              restarted.add(id);
            } else if (!fresh && (wasTransferring || bytes != file.bytesDone)) {
              resumed.add(id);
            }
          case DownloadFileState.downloaded:
            final hasStaged = staged != null && await _exists(staged);
            if (partLength == null && !hasStaged) {
              patches.add(_lostPatch(file, state));
              restarted.add(id);
              continue;
            }
            // A staged file only ever appears by a rename after its check
            // (and, encrypted, its decryption): a part file next to it is a
            // leftover, and without it the finisher accepts the staged one.
            if (hasStaged && partLength != null) {
              await _remover.deleteFile(part);
            }
            if (state != file.state) {
              patches.add(DownloadFilePatch(file.ordinal, state: state));
              redone.add(id);
            }
          case DownloadFileState.complete:
            final hasStaged = staged != null && await _exists(staged);
            if (!allComplete && !hasStaged) {
              if (partLength != null) await _remover.deleteFile(part);
              patches.add(_lostPatch(file, state));
              restarted.add(id);
            } else if (hasStaged && partLength != null) {
              await _remover.deleteFile(part);
            }
          case DownloadFileState.failed:
            break;
          case DownloadFileState.transferring ||
              DownloadFileState.verifying ||
              DownloadFileState.decrypting:
            throw StateError('Unreachable file state $state');
        }
      }

      DownloadEntryPatch? entryPatch;
      final wasActive = entry.state == DownloadEntryState.active;
      if (wasActive || entry.cellularOnce) {
        final moved = wasActive
            ? entryTransition(entry.state, EntryEvent.recover)
            : null;
        entryPatch = DownloadEntryPatch(
          state: moved is EntryMoved ? moved.state : null,
          stateReason: moved is EntryMoved
              ? Patch.set(moved.stateReason)
              : null,
          attentionFix: moved is EntryMoved
              ? Patch.set(moved.attentionFix)
              : null,
          cellularOnce: entry.cellularOnce ? false : null,
        );
        if (wasActive) requeued.add(entry.id);
      }
      if (entryPatch != null || patches.isNotEmpty) {
        await _store.update(entry.id, entry: entryPatch, files: patches);
      }
    }

    // Acknowledged only once the repair is written: a death before this
    // re-reports the transfer, and the file is no longer `transferring`.
    for (final id in finished.keys) {
      await _recovery!.acknowledge(id);
    }
    return ReconcileReport(
      requeued: requeued,
      resumed: resumed,
      restarted: restarted,
      adopted: adopted,
      redone: redone,
    );
  }

  static DownloadFilePatch _lostPatch(
    DownloadFileEntry file,
    DownloadFileState from,
  ) => DownloadFilePatch(
    file.ordinal,
    state: _move(from, FileEvent.lost),
    bytesDone: 0,
    etag: const Patch.set(null),
    lastModified: const Patch.set(null),
  );

  static bool _changes(DownloadFilePatch p) =>
      p.state != null ||
      p.bytesDone != null ||
      p.attempts != null ||
      p.etag != null ||
      p.lastModified != null;

  /// The length of the file at [path], or null when there is no file.
  Future<int?> _length(String path) async {
    final info = await _fs.stat(path);
    return info != null && info.isFile ? info.sizeBytes : null;
  }

  /// A file staged by an app version that named staged files by ordinal only
  /// (`staged/<n>`): renamed to [staged] (same folder, so atomic) unless the
  /// named file is already there. A rename that fails leaves the file, which
  /// then counts as not staged and is downloaded again.
  Future<void> _adoptLegacyStaged(
    String entryId,
    int ordinal,
    String staged,
  ) async {
    try {
      final legacy = _paths.legacyStagedFile(entryId, ordinal);
      if (await _exists(staged) || !await _exists(legacy)) return;
      await _fs.rename(legacy, staged);
    } on Object {
      // Not adopted; see above.
    }
  }

  Future<bool> _exists(String path) async =>
      (await _fs.stat(path))?.isFile ?? false;

  static DownloadFileState _move(DownloadFileState from, FileEvent event) {
    final t = fileTransition(from, event);
    if (t is FileMoved) return t.state;
    throw StateError('Download file machine refused: $t');
  }
}
