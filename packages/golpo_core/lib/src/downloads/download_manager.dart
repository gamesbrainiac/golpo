/// The download manager: enqueue and scheduling (add-search-and-downloads
/// design D8, spec "Persistent download queue" and "Concurrency limit").
///
/// How it stays consistent:
/// * One serial lane. Every enqueue, engine event and finishing result runs
///   one after another through it, so an engine that emits synchronously from
///   `start`, a duplicate event or an enqueue during scheduling cannot
///   interleave with a half-done change.
/// * Persist, then act. Each state change goes through `entryTransition` /
///   `fileTransition` and is written with one `DownloadStore.update` (one
///   transaction) before the engine is told; a crash at any point leaves an
///   entry and its files in a state the machines allow.
/// * The store is the truth for slots: the scheduler counts `active` rows, so
///   no more than [DownloadLimits.maxActiveEntries] are ever active, even
///   with rows left over from a previous run (the reconciler, task 3.13,
///   sends those back in line).
/// * In memory there is only what is in flight: which transfer id or finishing
///   step belongs to which entry. An event or result for anything not in
///   flight (unknown id, second completion, late event after a pause) is
///   ignored, so a slot cannot leak and a file cannot start twice.
///
/// Seams for later tasks, each narrow and named:
/// * [FileFinisher]: size/SHA-256 verification (3.8) and decryption (3.9).
/// * [DescriptorLookup]: re-requesting a descriptor after a restart (D10,
///   task 3.10); nothing secret is stored, so an entry without a descriptor
///   in memory asks it, and needs attention when it has none.
/// * [HandoffRegistry]: the per-kind hand-off handlers (3.14, companion texts).
/// * [DownloadFileRemover]: deleting part files, staged files and an entry's
///   directory (cancel, retry of a file that failed after its transfer).
/// * [DownloadKeyVault] (task 3.9): the content keys of an encrypted entry
///   are deleted when it is handed off or cancelled; the finisher deletes a
///   file's key once that file is staged. An entry that needs attention
///   keeps its keys, so retry can decrypt again.
/// * Controls (task 3.5): [DownloadManager.pause], `resume`, `cancel` and
///   `retry`. Each runs in the lane, so a control racing a completion ends in
///   exactly one persisted state; a refused one changes nothing. Cancel asks
///   the [CancelConfirmation] hook OUTSIDE the lane (a user may take minutes)
///   and re-checks the entry afterwards.
/// * Policy (3.11, 3.12): [NetworkPolicy] (connectivity, the Wi-Fi settings
///   and the one-off cellular override) and [StoragePolicy] (the start check,
///   the re-check before each further file and the disk-full pause) put an
///   entry in
///   `waiting` with a [WaitingReason] code. Waiting entries keep their queue
///   order and take no slot. A change of connectivity, settings or free
///   space re-runs the scheduler through the lane (no polling); a transfer
///   the policy turns away is stopped, keeping its part file. A disk-full
///   write (with a probe) pauses the entry into `low-storage` with its part
///   file kept, without counting an attempt, and holds the other active
///   entries that no longer fit; it is released only once the probe reports
///   more free space than when the disk filled and the check passes.
/// * [DownloadCleanup] (3.12): path-guarded deletion below the downloads root
///   (cancel) and [DownloadManager.sweepOrphans] (launch).
/// * [DescriptorRefresher] (3.10, part `download_manager_refresh.dart`):
///   an expiring descriptor is refreshed before a file starts, a 401, 403
///   or 410 refreshes and resumes; [DownloadManager.resumeAfterSignIn]
///   retries a plugin's entries that wait for sign-in.
/// * [DownloadReconciler] (3.13): restart recovery, run by
///   [DownloadManager.launch] before the sweep and the first scheduling.
/// * [QueueAheadEngine] (3.46): an engine that goes on without this process
///   gets the files behind the one started. Whatever takes an entry out of
///   `active`, and a descriptor refresh, first stops them all
///   ([DownloadManager._stopTransfers]).
/// * Retry with backoff (3.6) is not here: a failed transfer moves the entry
///   to needs-attention with fix [DownloadManager.retryFix].
///
/// Progress is throttled: a file's `bytes_done` is written at most once per
/// [DownloadLimits.progressFlushInterval] (and whenever the validators
/// change), and always on completion, failure, restart and pause.
library;

import 'dart:async';

import '../../acquisition/preparing_detail.dart';
import '../../library/db/tables.dart'
    show DownloadEntryState, DownloadFileState, DownloadKind;
import '../../library/drift_library_repository.dart'
    show IdGenerator, generateUuidV4;
import '../../playback/clock.dart';
import '../plugins/contracts/download_descriptor.dart';
import '../plugins/domain_allowlist.dart';
import 'descriptor_refresher.dart';
import 'download_cleanup.dart';
import 'download_file_remover.dart';
import 'download_keys.dart';
import 'download_limits.dart';
import 'download_models.dart';
import 'download_policy.dart';
import 'download_reconciler.dart';
import 'download_state_machine.dart';
import 'download_store.dart';
import 'handoff_registry.dart';
import 'preparing_entry.dart';
import 'staged_extension.dart';
import 'text_handoff_handler.dart' show textRemoveFix;
import 'transfer_engine.dart';

part 'download_manager_preparing.dart';
part 'download_manager_refresh.dart';

/// A title to download.
final class DownloadRequest {
  const DownloadRequest({
    required this.pluginId,
    required this.itemId,
    required this.title,
    required this.descriptor,
    this.kind = DownloadKind.audiobook,
    this.author,
    this.targetBookId,
    this.metadataJson,
  });

  /// The plugin that supplied the title.
  final String pluginId;

  /// The title's id at the plugin; with [pluginId], what a duplicate is.
  final String itemId;

  /// Display title and author.
  final String title;
  final String? author;

  /// Audiobook or text.
  final DownloadKind kind;

  /// The existing book a text entry is for; null for an audiobook.
  final String? targetBookId;

  /// The validated descriptor. Kept in memory only (it holds URLs, headers
  /// and keys); the store gets sizes, hashes and MIME types.
  final DownloadDescriptor descriptor;

  /// Hand-off data (chapters, metadata) stored with the entry.
  final String? metadataJson;
}

/// What [DownloadManager.enqueue] did.
sealed class EnqueueOutcome {
  const EnqueueOutcome();
}

/// A new entry was stored (as it was stored: `queued`; the scheduler may
/// have started it since).
final class EnqueueAccepted extends EnqueueOutcome {
  const EnqueueAccepted(this.record);

  final DownloadRecord record;
}

/// The title already has an open entry; nothing was stored.
final class EnqueueMerged extends EnqueueOutcome {
  const EnqueueMerged(this.existing);

  /// The text the user is shown.
  static const message = 'Already in downloads';

  /// The open entry the request was merged into.
  final DownloadEntry existing;

  String get userMessage => message;
}

/// The descriptor broke a [DownloadLimits] limit; nothing was stored.
final class EnqueueRejected extends EnqueueOutcome {
  const EnqueueRejected(this.violation);

  final DownloadLimitViolation violation;

  /// Always [DownloadLimits.rejectionCode] (`invalid-descriptor`).
  String get code => violation.code;
}

/// Whether a file of [sizeBytes] may have an unknown size: only the one file
/// of a `text` entry (everything else must state its size).
bool unknownSizeAllowed(DownloadEntry entry, int fileCount, int sizeBytes) =>
    entry.kind == DownloadKind.text &&
    fileCount == 1 &&
    sizeBytes == DownloadLimits.unknownFileSize;

/// The bytes [file] of [entry] still has to transfer, for the free-space
/// check: an unknown-size file counts at the cap
/// ([DownloadLimits.maxUnknownSizeBytes]).
int _bytesLeft(DownloadEntry entry, int fileCount, DownloadFileEntry file) =>
    unknownSizeAllowed(entry, fileCount, file.sizeBytes)
    ? DownloadLimits.maxUnknownSizeBytes - file.bytesDone
    : file.sizeBytes - file.bytesDone;

/// The `error_code` of a file that failed verification and is downloaded
/// again (task 3.8): `verify-mismatch:<n>` after `n` discards. The finisher
/// reads it to tell a first mismatch from the last one. Cleared when the
/// file passes, fails or is retried by the user.
String verifyMismatchCode(int discards) => 'verify-mismatch:$discards';

/// How many verification discards [errorCode] records (0 when none).
int verifyMismatchCount(String? errorCode) {
  const prefix = 'verify-mismatch:';
  if (errorCode == null || !errorCode.startsWith(prefix)) return 0;
  return int.tryParse(errorCode.substring(prefix.length)) ?? 0;
}

/// The result of one finishing step of a file.
sealed class FileStepResult {
  const FileStepResult();
}

/// The step succeeded.
final class FileStepPassed extends FileStepResult {
  const FileStepPassed();
}

/// Verification found the bytes wrong and they were discarded: the file is
/// transferred again. Only [FileFinisher.verify] may return it; from
/// [FileFinisher.decrypt] it fails the file with `decrypt-failed`.
final class FileStepDiscard extends FileStepResult {
  const FileStepDiscard();
}

/// The file cannot go on; the entry needs attention with [errorCode].
final class FileStepFailed extends FileStepResult {
  const FileStepFailed(this.errorCode);

  final String errorCode;
}

/// What happens to a file after its bytes are transferred. Verification
/// (task 3.8) and decryption (task 3.9) implement it; both write their output
/// so that [DownloadPaths.stagedFile] holds the plain file once decryption
/// (or, for plain files, verification) passes. A thrown error counts as
/// [FileStepFailed] (`verify-failed`, `decrypt-failed`).
abstract interface class FileFinisher {
  /// Checks [file] (state `verifying`) of [entry].
  Future<FileStepResult> verify(DownloadEntry entry, DownloadFileEntry file);

  /// Decrypts [file] (state `decrypting`) of an encrypted [entry].
  Future<FileStepResult> decrypt(DownloadEntry entry, DownloadFileEntry file);

  /// The manager no longer wants the result of the step running for file
  /// [ordinal] of [entryId] (pause, cancel, dispose): stop the work and leave
  /// the files alone. A no-op when nothing runs. The manager drops the
  /// step's late result either way.
  void abandon(String entryId, int ordinal);
}

/// Gives the descriptor of an [entry] the manager has none for in memory
/// (after a restart), or null when there is none. Throws
/// [DescriptorLookupRefused] when the plugin's account is the reason.
typedef DescriptorLookup = Future<DownloadDescriptor?> Function(
  DownloadEntry entry,
);

/// The plugin gave no descriptor because of its account: the entry needs
/// [attention], as after a refresh that ended so ([accountAttentionOf]).
final class DescriptorLookupRefused implements Exception {
  const DescriptorLookupRefused(this.attention);

  final RefreshAttention attention;

  @override
  String toString() => 'DescriptorLookupRefused(${attention.code})';
}

/// Where an entry's files live under the downloads directory (design D9).
/// Entry ids are host-generated, so no name comes from a plugin.
final class DownloadPaths {
  DownloadPaths(String root)
    : root = root.endsWith('/') ? root.substring(0, root.length - 1) : root;

  /// The downloads directory.
  final String root;

  /// Everything of one entry. [entryId] must be one path segment of
  /// letters, digits, `-` and `_` (task 3.7: a name from anywhere else can
  /// never become a path); anything else is an [ArgumentError].
  String entryDirectory(String entryId) {
    if (!_safeSegment.hasMatch(entryId)) {
      throw ArgumentError.value(entryId, 'entryId', 'not a host-generated id');
    }
    return '$root/$entryId';
  }

  static final _safeSegment = RegExp(
    '^[A-Za-z0-9_-]{1,${DownloadLimits.maxEntryIdLength}}\$',
  );

  /// The part file the engine appends to.
  String partFile(String entryId, int ordinal) =>
      '${entryDirectory(entryId)}/$ordinal.part';

  /// The verified, plain file handed off, named `<ordinal>.<extension>` so
  /// the library knows its format (see [stagedExtensionForMime]).
  String stagedFile(String entryId, int ordinal, String extension) =>
      '${entryDirectory(entryId)}/staged/$ordinal.$extension';

  /// [stagedFile] of [file] of [entry], the extension derived from the
  /// file's MIME type; null when the type names no importable format (the
  /// finisher fails such a file with [unsupportedFormatCode]). The ONE way
  /// to name a staged file.
  String? stagedFileOf(DownloadEntry entry, DownloadFileEntry file) {
    final extension = stagedExtensionForMime(entry.kind, file.mimeType);
    return extension == null
        ? null
        : stagedFile(entry.id, file.ordinal, extension);
  }

  /// Where an app version before SRD-340 staged file [ordinal]: named by its
  /// ordinal only. Only the reconciler reads it, to rename such a file.
  String legacyStagedFile(String entryId, int ordinal) =>
      '${entryDirectory(entryId)}/staged/$ordinal';

  /// The temporary plain output of decrypting a file, next to its
  /// [stagedPath] (same directory, so the rename is atomic).
  String decryptTempFile(String stagedPath) => '$stagedPath.decrypting';
}

/// The stable `error_code` / `state_reason` for a failed transfer.
String transferFailureCode(TransferFailureKind kind) => switch (kind) {
  TransferFailureKind.network => 'network',
  TransferFailureKind.server => 'server-error',
  TransferFailureKind.linkRejected => 'link-rejected',
  TransferFailureKind.notFound => 'not-found',
  TransferFailureKind.unsafeLink => 'unsafe-link',
  TransferFailureKind.tooMuchData => 'too-much-data',
  TransferFailureKind.storageFull => 'storage-full',
  TransferFailureKind.unknown => 'transfer-failed',
};

/// Asks the user whether to cancel [entry] (the UI shows its title). True
/// confirms; anything else, or a thrown error, declines.
typedef CancelConfirmation = Future<bool> Function(DownloadEntry entry);

/// What [DownloadManager.launch] did.
final class DownloadLaunchReport {
  const DownloadLaunchReport({required this.reconciled, required this.swept});

  final ReconcileReport reconciled;
  final DownloadSweepReport swept;
}

/// What a control (pause, resume, cancel, retry) did.
sealed class ControlOutcome {
  const ControlOutcome();
}

/// What [DownloadManager.cancelAllFor] did.
final class PluginCancelReport {
  const PluginCancelReport({required this.cancelled, required this.kept});

  /// Entries cancelled and deleted.
  final int cancelled;

  /// Entries in the hand-over window: the book stays in the library.
  final int kept;
}

/// The control was applied and persisted.
final class ControlDone extends ControlOutcome {
  const ControlDone();
}

/// The entry machine refused the event in the entry's [state]; nothing
/// changed.
final class ControlRefused extends ControlOutcome {
  const ControlRefused(this.state, this.rejection);

  final DownloadEntryState state;
  final TransitionRejection rejection;
}

/// There is no such entry (never existed, or already cancelled).
final class ControlNotFound extends ControlOutcome {
  const ControlNotFound();
}

/// Cancel only: the user declined, or no confirmation hook is set; nothing
/// changed.
final class ControlDeclined extends ControlOutcome {
  const ControlDeclined();
}

/// Cancel only: the finished book is being handed to the library, or was
/// already; the hand-off is not undone, the book stays in the library and
/// nothing is deleted (owner decision of 2026-12-22).
final class ControlAlreadyFinished extends ControlOutcome {
  const ControlAlreadyFinished();
}

/// Cancel only: a confirmation for the entry is already open; this call did
/// nothing.
final class ControlBusy extends ControlOutcome {
  const ControlBusy();
}

/// Owns the download queue: stores entries and runs them.
final class DownloadManager {
  /// Starts listening to [engine]. [allowlistFor] gives a plugin's network
  /// allowlist (from its manifest) for each transfer. [idGenerator] makes
  /// entry and book ids (default UUID v4). [descriptorLookup] defaults to
  /// none (an entry whose descriptor is not in memory needs attention).
  /// [confirmCancel] is the user's confirmation before a cancel deletes
  /// anything; without it every cancel is declined. [keyVault] holds the
  /// content keys of encrypted entries (deleted at hand-off and cancel).
  DownloadManager({
    required this._store,
    required TransferEngine engine,
    required this._clock,
    required this._paths,
    required this._finisher,
    required this._handoff,
    required this._allowlistFor,
    DescriptorLookup? descriptorLookup,
    IdGenerator? idGenerator,
    this._confirmCancel,
    DownloadFileRemover? fileRemover,
    DownloadCleanup? cleanup,
    DownloadKeyVault? keyVault,
    DescriptorRefresher? descriptorRefresher,
    NetworkConnectivity? connectivity,
    DownloadNetworkSettings? networkSettings,
    DownloadFreeSpaceProbe? freeSpace,
    NetworkPolicy networkPolicy = const NetworkPolicy(),
    StoragePolicy storagePolicy = const StoragePolicy(),
  }) : _keys = keyVault,
       _refresher = descriptorRefresher,
       _engine = engine,
       _connectivity = connectivity,
       _netSettings = networkSettings,
       _freeSpace = freeSpace,
       _network = networkPolicy,
       _storage = storagePolicy,
       _cleanup = cleanup,
       _files = fileRemover ?? cleanup ?? const IoDownloadFileRemover(),
       _lookup = descriptorLookup,
       _newId = idGenerator ?? generateUuidV4 {
    _events = engine.events.listen(
      (event) => unawaited(_serial(() => _onEvent(event))),
    );
    // Without a source the matching policy is permissive.
    final watched = <Stream<Object?>>[
      ?connectivity?.kindChanges,
      ?networkSettings?.changes,
      ?freeSpace?.changes,
    ];
    for (final stream in watched) {
      _policyEvents.add(stream.listen((_) => _policyChanged()));
    }
  }

  /// The fix offered with every needs-attention state set here.
  static const retryFix = 'retry';

  /// Reason when no descriptor is known for an entry about to start.
  static const descriptorUnavailable = 'descriptor-unavailable';

  /// Reason when the descriptor has no file for a stored ordinal.
  static const descriptorMismatch = 'descriptor-changed';

  /// The fix of an entry whose plugin needs signing in (task 3.10).
  static const signInFix = 'sign-in';

  /// Reason when the hand-off handler refused or none is registered.
  static const handoffFailed = 'handoff-failed';

  final DownloadStore _store;
  final TransferEngine _engine;
  final Clock _clock;
  final DownloadPaths _paths;
  final FileFinisher _finisher;
  final HandoffRegistry _handoff;
  final DomainAllowlist Function(String pluginId) _allowlistFor;
  final DescriptorLookup? _lookup;
  final IdGenerator _newId;
  final CancelConfirmation? _confirmCancel;
  final DownloadFileRemover _files;
  final DownloadCleanup? _cleanup;

  /// Entries paused by a full disk, with the free bytes seen at that moment:
  /// released only when more is free than then.
  final Map<String, int> _diskFull = {};
  final DownloadKeyVault? _keys;
  final DescriptorRefresher? _refresher;
  final Set<String> _asking = {};
  late final StreamSubscription<TransferEvent> _events;
  final NetworkConnectivity? _connectivity;
  final DownloadNetworkSettings? _netSettings;
  final DownloadFreeSpaceProbe? _freeSpace;
  final NetworkPolicy _network;
  final StoragePolicy _storage;
  final List<StreamSubscription<Object?>> _policyEvents = [];

  /// Entries with a one-off cellular override. In memory on purpose: the
  /// override ends when the app restarts (the `cellular_once` column only
  /// mirrors it for the UI; a restart does not read it back).
  final Set<String> _cellularOnce = {};

  /// Descriptors of this run, by entry id. Never persisted (D10, D12).
  final Map<String, DownloadDescriptor> _descriptors = {};

  /// What is in flight, by entry id, and transfers by transfer id.
  final Map<String, _Work> _work = {};
  final Map<String, _Transfer> _transfers = {};

  /// Finishing and hand-off jobs running outside the lane.
  final Set<Future<void>> _side = {};

  Future<void> _tail = Future.value();
  bool _closed = false;
  final _changes = StreamController<void>.broadcast();

  /// Read-only view for the app's Downloads tab (task 3.37): fires after
  /// every step of the lane (an enqueue, an engine event, a control, a
  /// finishing or hand-off result), so a listener re-reads the store. A
  /// broadcast stream; closed by [dispose].
  Stream<void> get changes => _changes.stream;

  /// Read-only (task 3.37): the bytes the running transfer of [entryId] has
  /// written so far (newer than the throttled `bytes_done` in the store),
  /// or null when no transfer of it runs.
  ({int ordinal, int bytesDone})? liveTransfer(String entryId) {
    final work = _work[entryId];
    return work is _Transfer
        ? (ordinal: work.ordinal, bytesDone: work.bytesDone)
        : null;
  }

  /// Read-only (task 3.37): the descriptor of [entryId] held in memory for
  /// this run, or null (never persisted).
  DownloadDescriptor? descriptorOf(String entryId) => _descriptors[entryId];

  /// Validates, merges or stores [request], then lets the scheduler start
  /// what fits. Limits are checked first: a violation stores nothing. The
  /// entry and its files are stored (one transaction) before any transfer
  /// is requested. A title with an open entry (queued, waiting, active,
  /// paused or needing attention) is merged into it.
  Future<EnqueueOutcome> enqueue(DownloadRequest request) {
    if (_closed) throw StateError('DownloadManager is disposed');
    final violation =
        request.kind == DownloadKind.text &&
            request.descriptor.files.length != 1
        ? DownloadLimitViolation.textNeedsOneFile
        : checkDownloadDescriptor(request.descriptor, kind: request.kind);
    if (violation != null) return Future.value(EnqueueRejected(violation));
    return _serial(() async {
      final open = await _store.findOpenByTitle(
        request.pluginId,
        request.itemId,
      );
      if (open.isNotEmpty) return EnqueueMerged(open.first);
      final descriptor = request.descriptor;
      final id = _newId();
      final record = await _store.enqueue(
        id: id,
        kind: request.kind,
        bookId: _newId(),
        targetBookId: request.targetBookId,
        pluginId: request.pluginId,
        itemId: request.itemId,
        title: request.title,
        author: request.author,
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
      _descriptors[id] = descriptor;
      await _fill();
      return EnqueueAccepted(record);
    });
  }

  /// Completes once nothing is queued in the lane and no finishing or
  /// hand-off job is running.
  Future<void> get idle async {
    while (true) {
      final tail = _tail;
      final side = List.of(_side);
      await tail;
      await Future.wait([
        for (final f in side) f.then<void>((_) {}, onError: (Object _) {}),
      ]);
      if (identical(tail, _tail) && _side.isEmpty) return;
    }
  }

  /// Stops listening to the engine and waits for the lane to drain. Never
  /// waits on a finishing or hand-off job: one that completes later is
  /// dropped (its file stays in its step, as after a crash). Transfers are
  /// not stopped.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    for (final work in _work.values.toList()) {
      if (work is _Finishing) _abandon(work);
      if (work is _Refreshing) _abandonRefresh(work.entryId);
    }
    await _events.cancel();
    for (final s in _policyEvents) {
      await s.cancel();
    }
    while (true) {
      final tail = _tail;
      await tail;
      if (identical(tail, _tail)) break;
    }
    await _changes.close();
  }

  // ------------------------------------------------------------- the lane

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = _tail.then((_) => op());
    _tail = result.then<void>(
      (_) => _notify(),
      onError: (Object _) => _notify(),
    );
    return result;
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void _launch(Future<void> Function() job) {
    late final Future<void> f;
    f = job().whenComplete(() => _side.remove(f));
    _side.add(f);
    unawaited(f);
  }

  // ------------------------------------------------------------ scheduler

  /// Applies the policies to every queued or waiting entry (holds the ones
  /// that must wait, releases the ones that may go), then starts queued
  /// entries, oldest first, while slots are free. Waiting entries take no
  /// slot and keep their queue order.
  Future<void> _fill() async {
    await _applyPolicies();
    while (true) {
      final active = await _store.queue(states: {DownloadEntryState.active});
      if (active.length >= DownloadLimits.maxActiveEntries) return;
      final queued = await _store.queue(states: {DownloadEntryState.queued});
      if (queued.isEmpty) return;
      // Moves the entry out of `queued` (active or needs attention) or throws,
      // so the loop always makes progress.
      await _start(queued.first);
    }
  }

  Future<void> _applyPolicies() async {
    if (_connectivity == null && _netSettings == null && _freeSpace == null) {
      return;
    }
    final candidates = await _store.queue(
      states: {DownloadEntryState.queued, DownloadEntryState.waiting},
    );
    if (candidates.isEmpty) return;
    final free = await _freeBytes();
    for (final entry in candidates) {
      final decision = await _decide(entry, free);
      final reason = decision.reason;
      if (reason != null) {
        await _hold(entry, reason);
      } else if (entry.state == DownloadEntryState.waiting) {
        final moved = _entryMove(entry.state, EntryEvent.release);
        await _store.update(entry.id, entry: _entryPatch(moved));
      }
    }
  }

  /// Free bytes, or null when there is no probe or it failed (storage then
  /// does not block).
  Future<int?> _freeBytes() async {
    final probe = _freeSpace;
    if (probe == null) return null;
    try {
      return await probe.freeBytes();
    } on Object {
      return null;
    }
  }

  Future<PolicyDecision> _decide(DownloadEntry entry, int? free) async {
    final connectivity = _connectivity;
    final settings = _netSettings;
    if (connectivity != null) {
      final net = _network.decide(
        entry,
        connectivity.kind,
        settings ?? _defaultSettings,
        oneOffCellular: _cellularOnce.contains(entry.id),
      );
      if (!net.allowed) return net;
    }
    if (free != null) {
      final files = await _store.files(entry.id);
      var remaining = 0;
      for (final f in files) {
        if (f.state != DownloadFileState.complete) {
          remaining += _bytesLeft(entry, files.length, f);
        }
      }
      final decision = _storage.check(remaining < 0 ? 0 : remaining, free);
      final full = _diskFull[entry.id];
      if (full != null) {
        if (free > full) {
          _diskFull.remove(entry.id);
        } else if (decision.allowed) {
          return PolicyDecision.wait(
            WaitingReason.storage,
            neededBytes: StoragePolicy.requiredFor(
              remaining < 0 ? 0 : remaining,
            ),
            freeBytes: free,
          );
        }
      }
      return decision;
    }
    return const PolicyDecision.allow();
  }

  /// Used only when a connectivity source is given without settings:
  /// the spec default (Wi-Fi only on).
  static final DownloadNetworkSettings _defaultSettings =
      DownloadNetworkSettings.defaults();

  /// Moves [entry] to `waiting` with [reason]. A transfer in flight is
  /// stopped at a safe point: the file goes back to its interrupted state
  /// with the bytes written so far, the part file is kept.
  ///
  /// [engineStopped]: the transfer already ended (it failed), so the engine
  /// is not asked to pause it. [uncountAttempt] gives back the attempt the
  /// file's start counted (a storage pause is not a retry).
  Future<void> _hold(
    DownloadEntry entry,
    WaitingReason reason, {
    bool engineStopped = false,
    bool uncountAttempt = false,
  }) async {
    if (entry.state == DownloadEntryState.waiting &&
        entry.stateReason == reason.code) {
      return;
    }
    final moved = _entryMove(entry.state, EntryEvent.hold, reason: reason.code);
    final work = _work[entry.id];
    final files = <DownloadFilePatch>[];
    if (work is _Transfer) {
      final stored = await _store.files(entry.id);
      final file = stored.firstWhere((f) => f.ordinal == work.ordinal);
      final interrupted = _fileMove(file.state, FileEvent.interrupt);
      files.add(
        DownloadFilePatch(
          work.ordinal,
          state: interrupted.state,
          bytesDone: work.bytesDone,
          attempts: uncountAttempt && file.attempts > 0
              ? file.attempts - 1
              : null,
          etag: Patch.set(work.etag),
          lastModified: Patch.set(work.lastModified),
        ),
      );
    }
    await _store.update(entry.id, entry: _entryPatch(moved), files: files);
    _forget(entry.id);
    await _stopTransfers(entry.id, engineStopped ? null : work);
  }

  /// Stops what the engine does for [entryId], keeping the part files: the
  /// transfer [work] is, and every file handed over behind it (they also run
  /// while the manager verifies or decrypts, when [work] is no transfer).
  Future<void> _stopTransfers(String entryId, _Work? work) async {
    if (work is _Transfer) await _engine.pause(work.transferId);
    if (_engine case final QueueAheadEngine ahead) await ahead.release(entryId);
  }

  void _policyChanged() {
    if (_closed) return;
    unawaited(_serial(_reschedule));
  }

  /// Looks at the free space again (a fresh read) and applies the same
  /// storage rule that paused an entry: one that now fits goes on by itself,
  /// one that still does not stays waiting. Called when the Downloads tab is
  /// shown, the app returns to the foreground, a timer ticks while an entry
  /// waits for storage, and by the "Try again" action (task 3.41). Completes
  /// when the scheduler has finished its pass.
  Future<void> recheckStorage() {
    if (_closed) return Future<void>.value();
    return _serial(_reschedule);
  }

  /// Re-evaluates after a policy input changed: stops active transfers the
  /// network policy now refuses, then lets [_fill] hold, release and start.
  Future<void> _reschedule() async {
    if (_closed) return;
    final connectivity = _connectivity;
    if (connectivity != null) {
      for (final work in List.of(_work.values)) {
        if (work is! _Transfer && work is! _Refreshing) continue;
        final record = await _store.find(work.entryId);
        if (record == null || record.entry.state != DownloadEntryState.active) {
          continue;
        }
        final net = _network.decide(
          record.entry,
          connectivity.kind,
          _netSettings ?? _defaultSettings,
          oneOffCellular: _cellularOnce.contains(work.entryId),
        );
        final reason = net.reason;
        if (reason != null) await _hold(record.entry, reason);
      }
    }
    await _fill();
  }

  /// "Download now on cellular": lets a waiting entry (waiting for Wi-Fi)
  /// use cellular until it completes, fails or is cancelled, or the app
  /// restarts. Saved settings are never touched. Offline entries and entries
  /// in other states are refused.
  Future<ControlOutcome> downloadNowOnCellular(String entryId) =>
      _serial(() async {
        final record = await _store.find(entryId);
        if (record == null) return const ControlNotFound();
        final entry = record.entry;
        if (entry.state != DownloadEntryState.waiting ||
            entry.stateReason != WaitingReason.wifi.code) {
          return ControlRefused(entry.state, TransitionRejection.notAllowed);
        }
        _cellularOnce.add(entryId);
        await _store.update(
          entryId,
          entry: const DownloadEntryPatch(cellularOnce: true),
        );
        await _fill();
        return const ControlDone();
      });

  /// Ends the one-off override of [entryId]; the patch part for the store.
  bool _endOverride(String entryId) => _cellularOnce.remove(entryId);

  Future<void> _start(DownloadEntry entry) async {
    // An entry recovered at launch (task 3.13) whose bytes are all in only
    // verifies, decrypts or hands off: it needs no descriptor.
    final needsBytes = (await _store.files(entry.id)).any(
      (f) =>
          f.state == DownloadFileState.pending ||
          f.state == DownloadFileState.transferring,
    );
    final missing = needsBytes ? await _ensureDescriptor(entry) : null;
    if (missing != null) {
      await _needAttention(
        entry.id,
        entry.state,
        missing.code,
        fix: missing.fix,
      );
      return;
    }
    await _advance(entry, start: _entryMove(entry.state, EntryEvent.start));
  }

  /// Makes sure [_descriptors] holds [entry]'s descriptor: the one in
  /// memory, or the [DescriptorLookup]'s (after a restart) once it matches
  /// the stored files structurally (file count, sizes, hashes, MIME types,
  /// scheme; `compareRefreshedDescriptor`). Null when it is there, else the
  /// needs-attention reason and fix: [descriptorUnavailable] or
  /// [descriptorMismatch] with [retryFix], or what the account needs
  /// ([DescriptorLookupRefused]).
  Future<({String code, String fix})?> _ensureDescriptor(
    DownloadEntry entry,
  ) async {
    if (_descriptors.containsKey(entry.id)) return null;
    final DownloadDescriptor? looked;
    try {
      looked = await _lookup?.call(entry);
    } on DescriptorLookupRefused catch (e) {
      return (code: e.attention.code, fix: e.attention.fix);
    }
    if (looked == null) return (code: descriptorUnavailable, fix: retryFix);
    final stored = await _store.find(entry.id);
    if (stored == null ||
        compareRefreshedDescriptor(stored, looked, looked) != null) {
      return (code: descriptorMismatch, fix: retryFix);
    }
    _descriptors[entry.id] = looked;
    return null;
  }

  /// Moves [entry] on to its first file that is not complete; [start] is the
  /// entry's own move, written together with the file's.
  Future<void> _advance(DownloadEntry entry, {EntryMoved? start}) async {
    final entryPatch = start == null ? null : _entryPatch(start);
    final files = await _store.files(entry.id);
    if (start == null && _freeSpace != null) {
      // Re-check before each further file: finished files stay, the entry
      // waits for space.
      final decision = await _decide(entry, await _freeBytes());
      final reason = decision.reason;
      if (reason == WaitingReason.storage) {
        await _hold(entry, reason!);
        return;
      }
    }
    DownloadFileEntry? next;
    for (final f in files) {
      if (f.state != DownloadFileState.complete) {
        next = f;
        break;
      }
    }
    if (next == null) {
      final record = entryPatch == null
          ? DownloadRecord(entry, files)
          : await _store.update(entry.id, entry: entryPatch);
      _beginHandoff(record);
      return;
    }
    // Nothing of this entry is in flight, so a file left mid-step (by a
    // crash or a pause during finishing) goes back to its last durable step.
    var state = next.state;
    final recovered = fileTransition(state, FileEvent.recover);
    if (recovered is FileMoved) state = recovered.state;
    switch (state) {
      case DownloadFileState.pending:
        await _beginTransfer(entry, next, entryPatch);
      case DownloadFileState.downloaded:
        await _beginVerify(entry.id, next.ordinal, state, entryPatch);
      case DownloadFileState.failed:
        await _needAttention(
          entry.id,
          entry.state,
          next.errorCode ?? 'file-failed',
        );
      case DownloadFileState.transferring ||
          DownloadFileState.verifying ||
          DownloadFileState.decrypting ||
          DownloadFileState.complete:
        throw StateError('Unreachable file state $state');
    }
  }

  Future<void> _beginTransfer(
    DownloadEntry entry,
    DownloadFileEntry file,
    DownloadEntryPatch? entryPatch,
  ) async {
    final missing = await _ensureDescriptor(entry);
    final descriptor = _descriptors[entry.id];
    if (missing != null ||
        descriptor == null ||
        file.ordinal >= descriptor.files.length) {
      await _needAttention(
        entry.id,
        entry.state,
        missing?.code ?? descriptorMismatch,
        fix: missing?.fix ?? retryFix,
      );
      return;
    }
    if (await _refreshBeforeStart(entry, entryPatch)) return;
    // Built before anything is written, so a failing allowlist lookup leaves
    // the rows untouched.
    final files = await _store.files(entry.id);
    final request = _requestFor(entry, files, file, descriptor);
    final begin = _fileMove(DownloadFileState.pending, FileEvent.begin);
    await _store.update(
      entry.id,
      entry: entryPatch,
      files: [
        DownloadFilePatch(
          file.ordinal,
          state: begin.state,
          attempts: file.attempts + 1,
          // The mismatch count survives the re-download: it is what makes
          // the last mismatch final (task 3.8).
          errorCode: verifyMismatchCount(file.errorCode) > 0
              ? null
              : const Patch.set(null),
        ),
      ],
    );
    final transfer = _Transfer(
      entry.id,
      file.ordinal,
      request.id,
      bytesDone: file.bytesDone,
      etag: file.etag,
      lastModified: file.lastModified,
      lastFlush: _clock.now(),
    );
    // Registered before the engine is called: an event it emits from inside
    // `start` runs after this step in the lane and finds the transfer.
    _work[entry.id] = transfer;
    _transfers[request.id] = transfer;
    if (descriptor.files[file.ordinal].secretBearing &&
        request.allowlist.isEmpty) {
      // No plugin pattern lies under the URL's domain: refused before any
      // request, as a refused link (never a URL in the code or the rows).
      await _failTransfer(
        transfer,
        transferFailureCode(TransferFailureKind.unsafeLink),
      );
      return;
    }
    try {
      await _engine.start(request);
    } on Object {
      if (_transfers[request.id] != transfer) rethrow;
      await _failTransfer(transfer, 'transfer-failed');
      return;
    }
    _handOverBehind(entry, files, file, descriptor);
  }

  /// Hands the engine the files behind [file] that still need bytes, when it
  /// can go on without this process ([QueueAheadEngine]). A file that cannot
  /// be asked for as it stands (the descriptor does not have it, a secret
  /// link off the plugin's hosts) ends the list: nothing is skipped, and the
  /// manager meets it in its turn.
  void _handOverBehind(
    DownloadEntry entry,
    List<DownloadFileEntry> files,
    DownloadFileEntry file,
    DownloadDescriptor descriptor,
  ) {
    final engine = _engine;
    if (engine is! QueueAheadEngine) return;
    final behind = <TransferRequest>[];
    for (final f in files) {
      if (f.ordinal <= file.ordinal) continue;
      // Bytes all in already (a report adopted at launch): not a gap.
      if (f.state != DownloadFileState.pending) continue;
      if (f.ordinal >= descriptor.files.length) break;
      final request = _requestFor(entry, files, f, descriptor);
      if (request.allowlist.isEmpty) break;
      behind.add(request);
    }
    if (behind.isNotEmpty) engine.handOver(behind);
  }

  /// What the engine is asked for [file], one of [files] of [entry].
  TransferRequest _requestFor(
    DownloadEntry entry,
    List<DownloadFileEntry> files,
    DownloadFileEntry file,
    DownloadDescriptor descriptor,
  ) {
    final source = descriptor.files[file.ordinal];
    // A URL carrying a plugin secret (marked by the gateway) goes only to the
    // plugin's hosts under its own registrable domain, on every hop
    // (add-librivox-debrid design D11); an unmarked URL keeps the plugin's
    // whole allowlist. Every engine checks each hop against this list.
    final pluginAllowlist = _allowlistFor(entry.pluginId);
    var total = 0;
    var before = 0;
    for (final f in files) {
      total += f.sizeBytes;
      if (f.ordinal < file.ordinal) before += f.sizeBytes;
    }
    return TransferRequest(
      entryId: entry.id,
      ordinal: file.ordinal,
      url: source.url,
      partFile: _paths.partFile(entry.id, file.ordinal),
      expectedBytes: file.sizeBytes,
      // Granted here and nowhere else: the one file of a text entry.
      maxBytesWhenUnknown:
          unknownSizeAllowed(entry, descriptor.files.length, file.sizeBytes)
          ? DownloadLimits.maxUnknownSizeBytes
          : null,
      allowlist: source.secretBearing
          ? pluginAllowlist.narrowedToDomainOf(source.url)
          : pluginAllowlist,
      offset: file.bytesDone,
      headers: source.headers,
      etag: file.etag,
      lastModified: file.lastModified,
      entryBytes: total,
      bytesBefore: before,
      pluginId: entry.pluginId,
      isText: entry.kind == DownloadKind.text,
    );
  }

  // --------------------------------------------------------------- events

  Future<void> _onEvent(TransferEvent event) async {
    final transfer = _transfers[event.id];
    if (transfer == null) return;
    switch (event) {
      case TransferProgress():
        // New validators are written at once: `If-Range` needs them.
        final validatorsChanged =
            (event.etag != null && event.etag != transfer.etag) ||
            (event.lastModified != null &&
                event.lastModified != transfer.lastModified);
        transfer
          ..bytesDone = event.bytesDone
          ..etag = event.etag ?? transfer.etag
          ..lastModified = event.lastModified ?? transfer.lastModified;
        final now = _clock.now();
        final due =
            now.difference(transfer.lastFlush) >=
            DownloadLimits.progressFlushInterval;
        if (!due && !validatorsChanged) return;
        transfer.lastFlush = now;
        await _store.update(
          transfer.entryId,
          files: [
            DownloadFilePatch(
              transfer.ordinal,
              bytesDone: transfer.bytesDone,
              etag: Patch.set(transfer.etag),
              lastModified: Patch.set(transfer.lastModified),
            ),
          ],
        );
      case TransferRestarted():
        transfer
          ..bytesDone = 0
          ..etag = null
          ..lastModified = null
          ..lastFlush = _clock.now();
        await _store.update(
          transfer.entryId,
          files: [
            DownloadFilePatch(
              transfer.ordinal,
              bytesDone: 0,
              etag: const Patch.set(null),
              lastModified: const Patch.set(null),
            ),
          ],
        );
      case TransferCompleted():
        final moved = _fileMove(
          DownloadFileState.transferring,
          FileEvent.transferred,
        );
        // A file enqueued without a size now has its real length, which
        // verification checks the staged file against.
        final stored = await _store.find(transfer.entryId);
        final storedFile = stored?.files
            .where((f) => f.ordinal == transfer.ordinal)
            .firstOrNull;
        final learnSize =
            stored != null &&
            storedFile != null &&
            unknownSizeAllowed(
              stored.entry,
              stored.files.length,
              storedFile.sizeBytes,
            );
        await _store.update(
          transfer.entryId,
          files: [
            DownloadFilePatch(
              transfer.ordinal,
              state: moved.state,
              bytesDone: event.bytes,
              sizeBytes: learnSize ? event.bytes : null,
              etag: Patch.set(transfer.etag),
              lastModified: Patch.set(transfer.lastModified),
            ),
          ],
        );
        _forget(transfer.entryId);
        await _beginVerify(
          transfer.entryId,
          transfer.ordinal,
          moved.state,
          null,
        );
        await _fill();
      case TransferFailed():
        if (event.kind == TransferFailureKind.storageFull &&
            _freeSpace != null) {
          await _pauseForStorage(transfer);
        } else if (event.kind == TransferFailureKind.linkRejected &&
            await _onLinkRejected(transfer)) {
          // A refresh took over; the part file is kept.
        } else {
          await _failTransfer(transfer, transferFailureCode(event.kind));
        }
        await _fill();
    }
  }

  /// The disk filled during [transfer]: the entry waits as `low-storage`
  /// with its part file kept and no attempt counted, and so does every other
  /// active entry that no longer fits.
  Future<void> _pauseForStorage(_Transfer transfer) async {
    final record = await _store.find(transfer.entryId);
    if (record == null) {
      _forget(transfer.entryId);
      return;
    }
    final free = await _freeBytes() ?? 0;
    _diskFull[transfer.entryId] = free;
    await _hold(
      record.entry,
      WaitingReason.storage,
      engineStopped: true,
      uncountAttempt: true,
    );
    for (final work in List.of(_work.values)) {
      if (work is! _Transfer) continue;
      final other = await _store.find(work.entryId);
      if (other == null || other.entry.state != DownloadEntryState.active) {
        continue;
      }
      final decision = await _decide(other.entry, free);
      final reason = decision.reason;
      if (reason != null) await _hold(other.entry, reason);
    }
  }

  Future<void> _failTransfer(_Transfer transfer, String code) async {
    final record = await _store.find(transfer.entryId);
    if (record == null) {
      _forget(transfer.entryId);
      return;
    }
    final file = _fileMove(
      DownloadFileState.transferring,
      FileEvent.fail,
      errorCode: code,
    );
    await _needAttention(
      transfer.entryId,
      record.entry.state,
      code,
      files: [
        DownloadFilePatch(
          transfer.ordinal,
          state: file.state,
          errorCode: Patch.set(file.errorCode),
          bytesDone:
              code == transferFailureCode(TransferFailureKind.tooMuchData)
              ? 0
              : transfer.bytesDone,
        ),
      ],
    );
  }

  // ------------------------------------------------------------ finishing

  Future<void> _beginVerify(
    String entryId,
    int ordinal,
    DownloadFileState from,
    DownloadEntryPatch? entryPatch,
  ) async {
    final moved = _fileMove(from, FileEvent.verify);
    final record = await _store.update(
      entryId,
      entry: entryPatch,
      files: [DownloadFilePatch(ordinal, state: moved.state)],
    );
    _runStep(record, ordinal, decrypt: false);
  }

  void _runStep(DownloadRecord record, int ordinal, {required bool decrypt}) {
    final work = _Finishing(record.entry.id, ordinal);
    _work[record.entry.id] = work;
    final file = record.files.firstWhere((f) => f.ordinal == ordinal);
    _launch(() async {
      FileStepResult result;
      try {
        result = decrypt
            ? await _finisher.decrypt(record.entry, file)
            : await _finisher.verify(record.entry, file);
      } on Object {
        result = FileStepFailed(decrypt ? 'decrypt-failed' : 'verify-failed');
      }
      if (_closed) return;
      await _serial(() => _onStep(work, result, decrypt: decrypt));
    });
  }

  Future<void> _onStep(
    _Finishing work,
    FileStepResult result, {
    required bool decrypt,
  }) async {
    if (_work[work.entryId] != work) return;
    _forget(work.entryId);
    final record = await _store.find(work.entryId);
    if (record == null || record.entry.state != DownloadEntryState.active) {
      return;
    }
    final file = record.files.firstWhere((f) => f.ordinal == work.ordinal);
    final expected = decrypt
        ? DownloadFileState.decrypting
        : DownloadFileState.verifying;
    if (file.state != expected) return;
    if (decrypt && result is FileStepDiscard) {
      result = const FileStepFailed('decrypt-failed');
    }
    switch (result) {
      case FileStepPassed():
        final event = decrypt
            ? FileEvent.decrypted
            : record.entry.encryptionScheme == null
            ? FileEvent.verifiedPlain
            : FileEvent.verifiedEncrypted;
        final moved = _fileMove(file.state, event);
        final updated = await _store.update(
          work.entryId,
          files: [
            DownloadFilePatch(
              work.ordinal,
              state: moved.state,
              errorCode: const Patch.set(null),
            ),
          ],
        );
        if (moved.state == DownloadFileState.decrypting) {
          _runStep(updated, work.ordinal, decrypt: true);
        } else {
          await _advance(updated.entry);
        }
      case FileStepDiscard():
        final moved = _fileMove(file.state, FileEvent.discard);
        final updated = await _store.update(
          work.entryId,
          files: [
            DownloadFilePatch(
              work.ordinal,
              state: moved.state,
              bytesDone: 0,
              errorCode: Patch.set(
                verifyMismatchCode(verifyMismatchCount(file.errorCode) + 1),
              ),
            ),
          ],
        );
        await _advance(updated.entry);
      case FileStepFailed(:final errorCode):
        final moved = _fileMove(
          file.state,
          FileEvent.fail,
          errorCode: errorCode,
        );
        await _needAttention(
          work.entryId,
          record.entry.state,
          errorCode,
          // Another try cannot change a file's type.
          fix: errorCode == unsupportedFormatCode ? textRemoveFix : retryFix,
          files: [
            DownloadFilePatch(
              work.ordinal,
              state: moved.state,
              errorCode: Patch.set(moved.errorCode),
            ),
          ],
        );
    }
    await _fill();
  }

  void _beginHandoff(DownloadRecord record) {
    final entry = record.entry;
    final work = _HandingOff(entry.id);
    _work[entry.id] = work;
    final files = <HandoffFile>[];
    var unsupported = false;
    for (final f in record.files) {
      final path = _paths.stagedFileOf(entry, f);
      if (path == null) {
        unsupported = true;
        break;
      }
      files.add(
        HandoffFile(ordinal: f.ordinal, path: path, mimeType: f.mimeType),
      );
    }
    final request = HandoffRequest(entry: entry, files: files);
    _launch(() async {
      HandoffRefused? failure;
      try {
        // A file of an unknown type never gets here (the finisher refuses
        // it); an entry that did is refused rather than handed over unnamed.
        if (unsupported) throw const HandoffRefused(unsupportedFormatCode);
        await _handoff.handOff(request);
      } on HandoffRefused catch (e) {
        failure = e;
      } on Object {
        failure = const HandoffRefused(handoffFailed);
      }
      try {
        if (_closed) return;
        await _serial(() => _onHandedOff(work, failure: failure));
      } finally {
        work.done.complete();
      }
    });
  }

  Future<void> _onHandedOff(
    _HandingOff work, {
    required HandoffRefused? failure,
  }) async {
    if (_work[work.entryId] != work) return;
    _forget(work.entryId);
    final record = await _store.find(work.entryId);
    if (record == null || record.entry.state != DownloadEntryState.active) {
      return;
    }
    if (failure == null) {
      final moved = _entryMove(record.entry.state, EntryEvent.finish);
      // Keys go BEFORE `finished` is written: the destination holds the
      // files now, and a death in between only repeats the idempotent
      // hand-off at the next launch (task 3.13), so no key outlives a
      // finished entry.
      await _deleteKeys(record.entry);
      await _store.update(
        work.entryId,
        entry: DownloadEntryPatch(
          state: moved.state,
          stateReason: const Patch.set(null),
          attentionFix: const Patch.set(null),
          cellularOnce: false,
          finishedAt: Patch.set(_clock.now().toUtc()),
        ),
      );
      _descriptors.remove(work.entryId);
      _refresher?.forget(work.entryId);
      _endOverride(work.entryId);
      // The order of the hand-off is: the library commits, the commit
      // callback runs (the player switches sources), the library deletes the
      // staged files, THEN `finished` is written, then the folder goes. A
      // death between any two steps repeats the idempotent hand-off at the
      // next launch; one after `finished` leaves the folder to the sweep.
      await _removeEntryFolder(work.entryId);
    } else {
      await _needAttention(
        work.entryId,
        record.entry.state,
        failure.code,
        fix: failure.fix ?? retryFix,
      );
    }
    await _fill();
  }

  /// Deletes the folder of a finished entry (staged files, leftovers).
  /// Best effort: the launch sweep removes what stays.
  Future<void> _removeEntryFolder(String entryId) async {
    try {
      await _files.deleteDirectory(_paths.entryDirectory(entryId));
    } on Object {
      // Left for the next launch's sweep (`SweepEntry.isFinished`).
    }
  }

  // ------------------------------------------------------------- controls

  /// Pauses a queued, waiting or active entry: persists, then stops its
  /// transfer keeping the part file, frees the slot and starts the next
  /// title. A late event of the stopped transfer is ignored.
  ///
  /// While the entry is being handed to the library the pause waits for the
  /// hand-off's result, then meets the entry as it is (finished or needing
  /// attention: refused by the machine).
  Future<ControlOutcome> pause(String entryId) async {
    final handing = _work[entryId];
    if (handing is _HandingOff) await handing.done.future;
    return _pause(entryId);
  }

  Future<ControlOutcome> _pause(String entryId) => _serial(() async {
    final record = await _store.find(entryId);
    if (record == null) return const ControlNotFound();
    final moved = entryTransition(record.entry.state, EntryEvent.pause);
    if (moved is! EntryMoved) return _refused(record.entry.state, moved);
    final work = _work[entryId];
    final files = <DownloadFilePatch>[];
    if (work is _Transfer) {
      final file = record.files.firstWhere((f) => f.ordinal == work.ordinal);
      final interrupted = _fileMove(file.state, FileEvent.interrupt);
      files.add(
        DownloadFilePatch(
          work.ordinal,
          state: interrupted.state,
          bytesDone: work.bytesDone,
          etag: Patch.set(work.etag),
          lastModified: Patch.set(work.lastModified),
        ),
      );
    }
    await _store.update(entryId, entry: _entryPatch(moved), files: files);
    _forget(entryId);
    await _stopTransfers(entryId, work);
    await _fill();
    return const ControlDone();
  });

  /// Puts a paused entry back in line. It keeps its place by enqueue order
  /// ("process entries in the order added"), so it starts before titles
  /// added after it, and continues from its saved offset.
  Future<ControlOutcome> resume(String entryId) =>
      _reenter(entryId, EntryEvent.resume, retryFiles: false);

  /// Retries an entry that needs attention from its last verified file:
  /// complete files stay complete, failed files go back to pending (a file
  /// that failed after its transfer starts again from zero, its part and
  /// staged files deleted), the reason is cleared and the entry is queued.
  ///
  /// An entry that stopped while PREPARING has no files: "Try again" puts it
  /// back in `preparing` instead (design D15); the download step asks the
  /// plugin again at once.
  Future<ControlOutcome> retry(String entryId) async {
    final record = await _store.find(entryId);
    if (record != null &&
        record.files.isEmpty &&
        record.entry.state == DownloadEntryState.needsAttention) {
      await restartPreparing(entryId);
      return const ControlDone();
    }
    return _reenter(entryId, EntryEvent.retry, retryFiles: true);
  }

  Future<ControlOutcome> _reenter(
    String entryId,
    EntryEvent event, {
    required bool retryFiles,
  }) => _serial(() async {
    final record = await _store.find(entryId);
    if (record == null) return const ControlNotFound();
    final moved = entryTransition(record.entry.state, event);
    if (moved is! EntryMoved) return _refused(record.entry.state, moved);
    _diskFull.remove(entryId);
    if (retryFiles) _refresher?.reset(entryId);
    final patches = <DownloadFilePatch>[];
    final restarted = <int>[];
    if (retryFiles) {
      final transferCodes = {
        for (final k in TransferFailureKind.values) transferFailureCode(k),
      };
      for (final f in record.files) {
        if (f.state != DownloadFileState.failed) continue;
        final again = _fileMove(f.state, FileEvent.retry);
        // A transfer failure keeps its bytes; a verify or decrypt failure
        // means the bytes are suspect.
        final fresh = !transferCodes.contains(f.errorCode);
        if (fresh) restarted.add(f.ordinal);
        patches.add(
          DownloadFilePatch(
            f.ordinal,
            state: again.state,
            errorCode: const Patch.set(null),
            bytesDone: fresh ? 0 : null,
            etag: fresh ? const Patch.set(null) : null,
            lastModified: fresh ? const Patch.set(null) : null,
          ),
        );
      }
    }
    await _store.update(entryId, entry: _entryPatch(moved), files: patches);
    for (final ordinal in restarted) {
      await _files.deleteFile(_paths.partFile(entryId, ordinal));
      final file = record.files.firstWhere((f) => f.ordinal == ordinal);
      final staged = _paths.stagedFileOf(record.entry, file);
      if (staged != null) await _files.deleteFile(staged);
    }
    await _fill();
    return const ControlDone();
  });

  /// The plugin's account orchestration reports a sign-in to [pluginId]
  /// (design D10): every entry of that plugin that needs attention with the
  /// [signInFix] is retried, each a new refresh run. Returns how many.
  Future<int> resumeAfterSignIn(String pluginId) async {
    final entries = await _store.queue(
      states: {DownloadEntryState.needsAttention},
    );
    var resumed = 0;
    for (final e in entries) {
      if (e.pluginId != pluginId || e.attentionFix != signInFix) continue;
      if (await retry(e.id) is ControlDone) resumed++;
    }
    return resumed;
  }

  /// Cancels an entry after the user confirms it: the rows are removed
  /// first, then the transfer is cancelled and the entry's part files,
  /// staged files and directory are deleted (a failing delete leaves an
  /// orphan directory but never a row). Declining, or no hook, changes
  /// nothing. The entry's content keys are deleted from the key vault last.
  Future<ControlOutcome> cancel(String entryId) async {
    if (_closed) throw StateError('DownloadManager is disposed');
    if (!_asking.add(entryId)) return const ControlBusy();
    try {
      if (_work[entryId] is _HandingOff) return const ControlAlreadyFinished();
      final first = await _store.find(entryId);
      if (first == null) return const ControlNotFound();
      final probe = entryTransition(first.entry.state, EntryEvent.cancel);
      if (probe is! EntryRemoved) return _refused(first.entry.state, probe);
      var confirmed = false;
      try {
        confirmed = await (_confirmCancel?.call(first.entry) ?? false);
      } on Object {
        confirmed = false;
      }
      if (!confirmed) return const ControlDeclined();
      return await _serial(() => _cancelNow(entryId));
    } finally {
      _asking.remove(entryId);
    }
  }

  /// The cancel itself, in the lane: no confirmation (the caller has it).
  Future<ControlOutcome> _cancelNow(String entryId) async {
    // The hand-off may have begun while the user was confirming.
    if (_work[entryId] is _HandingOff) return const ControlAlreadyFinished();
    final record = await _store.find(entryId);
    if (record == null) return const ControlNotFound();
    final t = entryTransition(record.entry.state, EntryEvent.cancel);
    if (t is! EntryRemoved) return _refused(record.entry.state, t);
    final work = _work[entryId];
    await _store.delete(entryId);
    _endOverride(entryId);
    _diskFull.remove(entryId);
    _forget(entryId);
    _descriptors.remove(entryId);
    _refresher?.forget(entryId);
    if (work is _Transfer) await _engine.cancel(work.transferId);
    await _stopTransfers(entryId, null);
    try {
      await _files.deleteDirectory(_paths.entryDirectory(entryId));
    } on Object {
      // Rows are gone; an orphan directory is all that can remain, and
      // the next launch's sweep removes it.
    }
    await _deleteKeys(record.entry);
    await _fill();
    return const ControlDone();
  }

  /// How many entries of [pluginId] are in progress: every one that is not
  /// finished and not in the hand-over window (adding to library, which a
  /// cancel cannot undo: the book stays). Read-only.
  Future<int> inProgressCountFor(String pluginId) async {
    final entries = await _store.queue();
    return [
      for (final e in entries)
        if (e.pluginId == pluginId &&
            e.state != DownloadEntryState.finished &&
            _work[e.id] is! _HandingOff)
          e,
    ].length;
  }

  /// Cancels every in-progress entry of [pluginId] without asking (the user
  /// confirmed the plugin's removal), through the normal cancel path: rows
  /// and partial files go, no failure or retry state is left. An entry in the
  /// hand-over window stays and is counted in [PluginCancelReport.kept].
  Future<PluginCancelReport> cancelAllFor(String pluginId) async {
    if (_closed) throw StateError('DownloadManager is disposed');
    var cancelled = 0;
    var kept = 0;
    final entries = await _store.queue();
    for (final e in entries) {
      if (e.pluginId != pluginId || e.state == DownloadEntryState.finished) {
        continue;
      }
      final outcome = await _serial(() => _cancelNow(e.id));
      switch (outcome) {
        case ControlDone():
          cancelled++;
        case ControlAlreadyFinished():
          kept++;
        default:
          break;
      }
    }
    return PluginCancelReport(cancelled: cancelled, kept: kept);
  }

  /// The launch sequence (task 3.13), in this order: [reconciler] brings
  /// the stored queue back in line with the disk and the engine, then
  /// [sweepOrphans] removes what no entry refers to (so it never removes a
  /// file the reconciler adopts), then the scheduler starts what fits. Call
  /// once at launch, before anything is enqueued; each step runs in the
  /// lane, and entries with work of this process in flight are left alone.
  Future<DownloadLaunchReport> launch(DownloadReconciler reconciler) async {
    if (_closed) throw StateError('DownloadManager is disposed');
    final reconciled = await _serial(
      () => reconciler.reconcile(
        isBusy: (id) => _work.containsKey(id) || _cellularOnce.contains(id),
      ),
    );
    final swept = await sweepOrphans();
    await _serial(_fill);
    return DownloadLaunchReport(reconciled: reconciled, swept: swept);
  }

  /// Removes, under the downloads directory only, what no entry refers to
  /// (see [DownloadCleanup.sweep]). Call once at launch; it runs in the lane,
  /// so it never overlaps a transfer or finishing step of the same entry. A
  /// failed removal is found and retried by the next launch. Empty without a
  /// [DownloadCleanup].
  Future<DownloadSweepReport> sweepOrphans() => _serial(() async {
    final cleanup = _cleanup;
    if (cleanup == null) return const DownloadSweepReport();
    final entries = <SweepEntry>[];
    for (final e in await _store.queue()) {
      entries.add(
        SweepEntry(
          id: e.id,
          fileCount: (await _store.files(e.id)).length,
          isActive: e.state == DownloadEntryState.active,
          isFinished: e.state == DownloadEntryState.finished,
        ),
      );
    }
    return cleanup.sweep(entries, isBusy: _work.containsKey);
  });

  /// What an entry waiting as `low-storage` needs and has (the text for the
  /// user and the "Manage storage" action), or null when it is not waiting
  /// for storage or the free space is unknown.
  Future<StorageShortfall?> storageShortfall(String entryId) async {
    final record = await _store.find(entryId);
    if (record == null ||
        record.entry.state != DownloadEntryState.waiting ||
        record.entry.stateReason != WaitingReason.storage.code) {
      return null;
    }
    final free = await _freeBytes();
    if (free == null) return null;
    var remaining = 0;
    for (final f in record.files) {
      if (f.state != DownloadFileState.complete) {
        remaining += _bytesLeft(record.entry, record.files.length, f);
      }
    }
    return StorageShortfall(
      neededBytes: StoragePolicy.requiredFor(remaining < 0 ? 0 : remaining),
      freeBytes: free,
    );
  }

  static ControlRefused _refused(DownloadEntryState state, EntryTransition t) =>
      ControlRefused(
        state,
        t is EntryRefused ? t.rejection : TransitionRejection.notAllowed,
      );

  // -------------------------------------------------------------- helpers

  Future<void> _needAttention(
    String entryId,
    DownloadEntryState from,
    String reason, {
    List<DownloadFilePatch> files = const [],
    String fix = retryFix,
  }) async {
    final moved = _entryMove(
      from,
      EntryEvent.needAttention,
      reason: reason,
      fix: fix,
    );
    final patch = _entryPatch(moved);
    await _store.update(
      entryId,
      entry: _endOverride(entryId)
          ? DownloadEntryPatch(
              state: patch.state,
              stateReason: patch.stateReason,
              attentionFix: patch.attentionFix,
              cellularOnce: false,
            )
          : patch,
      files: files,
    );
    _forget(entryId);
    await _stopTransfers(entryId, null);
  }

  /// Deletes [entry]'s content keys. A vault that fails leaves the key for
  /// the next cleanup (spec "Cleanup"); the entry's state is already
  /// written, so the failure is not the entry's.
  Future<void> _deleteKeys(DownloadEntry entry) async {
    final keys = _keys;
    if (keys == null || entry.encryptionScheme == null) return;
    try {
      await keys.deleteEntry(entry);
    } on Object {
      // Never rethrown: its text could name anything.
    }
  }

  void _forget(String entryId) {
    final work = _work.remove(entryId);
    if (work is _Transfer) _transfers.remove(work.transferId);
    if (work is _Finishing) _abandon(work);
    if (work is _Refreshing) _abandonRefresh(entryId);
  }

  void _abandon(_Finishing work) {
    try {
      _finisher.abandon(work.entryId, work.ordinal);
    } on Object {
      // Stopping is best effort; the result is dropped anyway.
    }
  }

  static DownloadEntryPatch _entryPatch(EntryMoved m) => DownloadEntryPatch(
    state: m.state,
    stateReason: Patch.set(m.stateReason),
    attentionFix: Patch.set(m.attentionFix),
  );

  static EntryMoved _entryMove(
    DownloadEntryState from,
    EntryEvent event, {
    String? reason,
    String? fix,
  }) {
    final t = entryTransition(from, event, reason: reason, fix: fix);
    if (t is EntryMoved) return t;
    throw StateError('Download entry machine refused: $t');
  }

  static FileMoved _fileMove(
    DownloadFileState from,
    FileEvent event, {
    String? errorCode,
  }) {
    final t = fileTransition(from, event, errorCode: errorCode);
    if (t is FileMoved) return t;
    throw StateError('Download file machine refused: $t');
  }
}

/// Something of one entry in flight.
sealed class _Work {
  _Work(this.entryId);

  final String entryId;
}

/// A file transfer the engine is running.
final class _Transfer extends _Work {
  _Transfer(
    super.entryId,
    this.ordinal,
    this.transferId, {
    required this.bytesDone,
    required this.etag,
    required this.lastModified,
    required this.lastFlush,
  });

  final int ordinal;
  final String transferId;
  int bytesDone;
  String? etag;
  String? lastModified;
  DateTime lastFlush;
}

/// A verification or decryption step running.
final class _Finishing extends _Work {
  _Finishing(super.entryId, this.ordinal);

  final int ordinal;
}

/// The hand-off handler running.
final class _HandingOff extends _Work {
  _HandingOff(super.entryId);

  /// Completes when the hand-off's result is applied (or dropped).
  final Completer<void> done = Completer<void>();
}
