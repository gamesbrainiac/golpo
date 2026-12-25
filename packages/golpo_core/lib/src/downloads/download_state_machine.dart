/// Entry and file state machines of the download queue (design D8).
///
/// Both are pure and total: `state + event` gives a new state or a typed
/// rejection, and every pair not listed in the tables below is a rejection,
/// never a silent no-op. The stored string values are the enums of the
/// download tables (`DownloadEntryState`, `DownloadFileState`), unchanged.
/// The manager (task 3.4) decides which event happens; this file only says
/// what each one means.
library;

import '../../library/db/tables.dart'
    show DownloadEntryState, DownloadFileState;

// ---------------------------------------------------------------- entries

/// Something that happens to an entry.
enum EntryEvent {
  /// The scheduler gave the entry a slot (from queued or waiting).
  start,

  /// A policy (network, storage) blocks the entry; needs a reason code.
  hold,

  /// The policy that held the entry cleared; it goes back in line.
  release,

  /// The user paused it.
  pause,

  /// The user resumed a paused entry; it goes back in line.
  resume,

  /// It stopped until the user acts; needs a reason code, may name a fix.
  needAttention,

  /// The user retried, or the fix (sign-in) was done; back in line.
  retry,

  /// Every file is complete and the hand-off handler confirmed.
  finish,

  /// The user cancelled (after confirming); the entry is removed.
  cancel,

  /// The user removed a finished entry from the list.
  remove,

  /// The app started again and found the entry active: the transfer died
  /// with the process, so it is back in line.
  recover,

  /// "Try again" on an entry that needs attention while it was PREPARING
  /// (it has no files): back to `preparing` (design D15).
  prepareAgain,
}

/// Why an entry event was refused.
enum TransitionRejection {
  /// The event is not allowed in this state.
  notAllowed,

  /// `hold` and `needAttention` need a non-empty reason code.
  missingReason,
}

/// The result of [entryTransition].
sealed class EntryTransition {
  const EntryTransition();
}

/// The entry moves to [state]; [stateReason] and [attentionFix] are the new
/// values of those columns (null clears them).
final class EntryMoved extends EntryTransition {
  const EntryMoved(this.state, {this.stateReason, this.attentionFix});

  final DownloadEntryState state;
  final String? stateReason;
  final String? attentionFix;

  @override
  bool operator ==(Object other) =>
      other is EntryMoved &&
      other.state == state &&
      other.stateReason == stateReason &&
      other.attentionFix == attentionFix;

  @override
  int get hashCode => Object.hash(state, stateReason, attentionFix);

  @override
  String toString() => 'EntryMoved($state, $stateReason, $attentionFix)';
}

/// The entry and its data go away.
final class EntryRemoved extends EntryTransition {
  const EntryRemoved();

  @override
  String toString() => 'EntryRemoved()';
}

/// The event was refused; nothing changes.
final class EntryRefused extends EntryTransition {
  const EntryRefused(this.from, this.event, this.rejection);

  final DownloadEntryState from;
  final EntryEvent event;
  final TransitionRejection rejection;

  @override
  String toString() => 'EntryRefused($from, $event, $rejection)';
}

const _live = {
  DownloadEntryState.preparing,
  DownloadEntryState.queued,
  DownloadEntryState.waiting,
  DownloadEntryState.active,
  DownloadEntryState.paused,
  DownloadEntryState.needsAttention,
};

/// Where each event may happen and where it leads (`null` = removed).
/// Anything absent is refused.
final Map<EntryEvent, Map<DownloadEntryState, DownloadEntryState?>>
entryTransitions = {
  EntryEvent.start: {
    DownloadEntryState.queued: DownloadEntryState.active,
    DownloadEntryState.waiting: DownloadEntryState.active,
  },
  EntryEvent.hold: {
    DownloadEntryState.queued: DownloadEntryState.waiting,
    DownloadEntryState.waiting: DownloadEntryState.waiting,
    DownloadEntryState.active: DownloadEntryState.waiting,
  },
  EntryEvent.release: {DownloadEntryState.waiting: DownloadEntryState.queued},
  EntryEvent.pause: {
    DownloadEntryState.queued: DownloadEntryState.paused,
    DownloadEntryState.waiting: DownloadEntryState.paused,
    DownloadEntryState.active: DownloadEntryState.paused,
  },
  EntryEvent.resume: {DownloadEntryState.paused: DownloadEntryState.queued},
  EntryEvent.needAttention: {
    DownloadEntryState.preparing: DownloadEntryState.needsAttention,
    DownloadEntryState.queued: DownloadEntryState.needsAttention,
    DownloadEntryState.waiting: DownloadEntryState.needsAttention,
    DownloadEntryState.active: DownloadEntryState.needsAttention,
    DownloadEntryState.needsAttention: DownloadEntryState.needsAttention,
  },
  EntryEvent.retry: {
    DownloadEntryState.needsAttention: DownloadEntryState.queued,
  },
  EntryEvent.finish: {DownloadEntryState.active: DownloadEntryState.finished},
  EntryEvent.cancel: {for (final s in _live) s: null},
  EntryEvent.remove: {DownloadEntryState.finished: null},
  EntryEvent.recover: {DownloadEntryState.active: DownloadEntryState.queued},
  EntryEvent.prepareAgain: {
    DownloadEntryState.needsAttention: DownloadEntryState.preparing,
  },
};

/// Applies [event] to an entry in [from]. [reason] (and [fix]) are the stable
/// codes for `hold` and `needAttention`; they are ignored by other events.
/// `retry`, `release`, `resume` and `recover` clear the reason and fix.
EntryTransition entryTransition(
  DownloadEntryState from,
  EntryEvent event, {
  String? reason,
  String? fix,
}) {
  final row = entryTransitions[event];
  if (row == null || !row.containsKey(from)) {
    return EntryRefused(from, event, TransitionRejection.notAllowed);
  }
  final to = row[from];
  if (to == null) return const EntryRemoved();
  final needsReason =
      event == EntryEvent.hold || event == EntryEvent.needAttention;
  if (needsReason && (reason == null || reason.isEmpty)) {
    return EntryRefused(from, event, TransitionRejection.missingReason);
  }
  return EntryMoved(
    to,
    stateReason: needsReason ? reason : null,
    attentionFix: event == EntryEvent.needAttention ? fix : null,
  );
}

// ------------------------------------------------------------------ files

/// Something that happens to one file of an entry.
enum FileEvent {
  /// The engine was told to transfer it.
  begin,

  /// The transfer stopped (pause, drop, retryable error); bytes are kept.
  interrupt,

  /// All bytes are on disk.
  transferred,

  /// Length and SHA-256 checking started.
  verify,

  /// Verified; the file is plain, so it is done.
  verifiedPlain,

  /// Verified; the file is encrypted and goes on to decryption.
  verifiedEncrypted,

  /// Verification failed once: the file is discarded and starts again.
  discard,

  /// Decryption succeeded.
  decrypted,

  /// The file cannot go on; needs an error code.
  fail,

  /// A failed file is tried again.
  retry,

  /// The app started again and found the file mid-flight.
  recover,

  /// The app started again and found the file's data gone from disk (no
  /// part file and no staged file): it starts again from zero. Not a
  /// failure (task 3.13).
  lost,
}

/// The result of [fileTransition].
sealed class FileTransition {
  const FileTransition();
}

/// The file moves to [state]; [errorCode] is the new value of that column
/// (null clears it).
final class FileMoved extends FileTransition {
  const FileMoved(this.state, {this.errorCode});

  final DownloadFileState state;
  final String? errorCode;

  @override
  bool operator ==(Object other) =>
      other is FileMoved &&
      other.state == state &&
      other.errorCode == errorCode;

  @override
  int get hashCode => Object.hash(state, errorCode);

  @override
  String toString() => 'FileMoved($state, $errorCode)';
}

/// The event was refused; nothing changes.
final class FileRefused extends FileTransition {
  const FileRefused(this.from, this.event, this.rejection);

  final DownloadFileState from;
  final FileEvent event;
  final TransitionRejection rejection;

  @override
  String toString() => 'FileRefused($from, $event, $rejection)';
}

/// Where each file event may happen and where it leads. Anything absent is
/// refused. `recover` sends in-flight work back to the last durable step:
/// verification and decryption are re-run from the downloaded bytes.
const Map<FileEvent, Map<DownloadFileState, DownloadFileState>>
fileTransitions = {
  FileEvent.begin: {DownloadFileState.pending: DownloadFileState.transferring},
  FileEvent.interrupt: {
    DownloadFileState.transferring: DownloadFileState.pending,
  },
  FileEvent.transferred: {
    DownloadFileState.transferring: DownloadFileState.downloaded,
  },
  FileEvent.verify: {DownloadFileState.downloaded: DownloadFileState.verifying},
  FileEvent.verifiedPlain: {
    DownloadFileState.verifying: DownloadFileState.complete,
  },
  FileEvent.verifiedEncrypted: {
    DownloadFileState.verifying: DownloadFileState.decrypting,
  },
  FileEvent.discard: {DownloadFileState.verifying: DownloadFileState.pending},
  FileEvent.decrypted: {
    DownloadFileState.decrypting: DownloadFileState.complete,
  },
  FileEvent.fail: {
    DownloadFileState.pending: DownloadFileState.failed,
    DownloadFileState.transferring: DownloadFileState.failed,
    DownloadFileState.downloaded: DownloadFileState.failed,
    DownloadFileState.verifying: DownloadFileState.failed,
    DownloadFileState.decrypting: DownloadFileState.failed,
  },
  FileEvent.retry: {DownloadFileState.failed: DownloadFileState.pending},
  FileEvent.recover: {
    DownloadFileState.transferring: DownloadFileState.pending,
    DownloadFileState.verifying: DownloadFileState.downloaded,
    DownloadFileState.decrypting: DownloadFileState.downloaded,
  },
  FileEvent.lost: {
    DownloadFileState.downloaded: DownloadFileState.pending,
    DownloadFileState.complete: DownloadFileState.pending,
  },
};

/// Applies [event] to a file in [from]. `fail` needs a non-empty [errorCode].
FileTransition fileTransition(
  DownloadFileState from,
  FileEvent event, {
  String? errorCode,
}) {
  final to = fileTransitions[event]?[from];
  if (to == null) {
    return FileRefused(from, event, TransitionRejection.notAllowed);
  }
  if (event == FileEvent.fail) {
    if (errorCode == null || errorCode.isEmpty) {
      return FileRefused(from, event, TransitionRejection.missingReason);
    }
    return FileMoved(to, errorCode: errorCode);
  }
  return FileMoved(to);
}
