/// The production [FileFinisher]: verification (add-search-and-downloads
/// task 3.8) and decryption (task 3.9), each in a worker isolate.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../download_keys.dart';
import '../download_limits.dart';
import '../download_manager.dart';
import '../download_models.dart';
import '../file_verification.dart';
import '../staged_extension.dart';
import 'file_decryptor.dart';

/// A [FileVerifier] that checks each file in its own short-lived isolate.
///
/// When [check]'s `stop` completes the worker is told to stop between two
/// chunks; one that has not exited after [stopGrace] is killed.
final class IsolateFileVerifier implements FileVerifier {
  const IsolateFileVerifier({this.stopGrace = DownloadLimits.verifyStopGrace});

  final Duration stopGrace;

  @override
  Future<VerifyOutcome> check(VerifyJob job, {Future<void>? stop}) async {
    final port = ReceivePort('golpo-verify');
    SendPort? control;
    Isolate? isolate;
    Timer? killTimer;
    var stopped = false;
    void onStop() {
      stopped = true;
      control?.send(_stopMessage);
      killTimer ??= Timer(stopGrace, () {
        isolate?.kill(priority: Isolate.immediate);
      });
    }

    unawaited(stop?.then((_) => onStop()));
    try {
      isolate = await Isolate.spawn(
        _verifyMain,
        _Start(job, port.sendPort),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'golpo-verify',
      );
      if (stopped) {
        killTimer ??= Timer(stopGrace, () {
          isolate?.kill(priority: Isolate.immediate);
        });
      }
      await for (final message in port) {
        switch (message) {
          case SendPort():
            control = message;
            if (stopped) message.send(_stopMessage);
          case final VerifyOutcome outcome:
            return outcome;
          case [_, _]:
            return VerifyOutcome.unreadable;
          case null:
            return stopped ? VerifyOutcome.stopped : VerifyOutcome.unreadable;
        }
      }
      return VerifyOutcome.unreadable;
    } finally {
      killTimer?.cancel();
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
  }
}

const _stopMessage = 'stop';

final class _Start {
  const _Start(this.job, this.reply);
  final VerifyJob job;
  final SendPort reply;
}

Future<void> _verifyMain(_Start start) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((message) {
    if (message == _stopMessage) stopped = true;
  });
  start.reply.send(control.sendPort);
  final outcome = await verifyFile(start.job, isStopped: () => stopped);
  control.close();
  Isolate.exit(start.reply, outcome);
}

/// Checks the file of [job] in the calling isolate, reading it in chunks of
/// [VerifyJob.chunkBytes].
Future<VerifyOutcome> verifyFile(
  VerifyJob job, {
  bool Function()? isStopped,
}) async {
  RandomAccessFile? file;
  try {
    file = await File(job.path).open();
    return await verifyByteStream(
      _chunks(file, job.chunkBytes),
      sizeBytes: job.sizeBytes,
      sha256Hex: job.sha256,
      isStopped: isStopped,
    );
  } on FileSystemException {
    return VerifyOutcome.unreadable;
  } finally {
    await file?.close();
  }
}

Stream<List<int>> _chunks(RandomAccessFile file, int chunkBytes) async* {
  while (true) {
    final chunk = await file.read(chunkBytes);
    if (chunk.isEmpty) return;
    yield chunk;
  }
}

/// Verifies a transferred file and, for a plain one, moves it to its staged
/// place. The entry's `sizeBytes` is required; `sha256` is checked when the
/// descriptor gave one.
///
/// * match: plain files are renamed (atomic, same volume) from the part file
///   to `DownloadPaths.stagedFileOf`; encrypted ones stay for decryption.
/// * short, long or wrong hash: the part file is deleted and the file is
///   transferred again, up to [DownloadLimits.maxVerificationRetries] times
///   (counted in the file's `error_code`, see [verifyMismatchCode]); then it
///   fails with [mismatchCode].
/// * unreadable file or failed move: fails with [ioErrorCode], not as a
///   mismatch.
/// * [abandon] stops the worker; the files are left as they are.
/// * a part file that is gone while its staged file exists was moved (or
///   decrypted) into place by an earlier run that was paused or stopped
///   before the manager recorded it: it passes as it is (the staged file
///   only ever appears by a rename after its check).
///
/// [decrypt] reads the file's key from the [DownloadKeyVault], decrypts the part file in
/// a worker isolate into `DownloadPaths.decryptTempFile`, flushes it, and
/// only then renames it to `DownloadPaths.stagedFileOf`; the part file is
/// deleted after the rename, and the file's key after that
/// ([DownloadKeyVault.deleteFile]). Any failure deletes the temporary
/// output, so no plain byte is left outside the staged file; the part file
/// stays (the manager decides: retry downloads again).
/// * tag mismatch (GCM), no key, or a key for another scheme: fails with
///   [decryptFailedCode] (shown as "Could not unlock this file").
/// * unreadable input, unwritable output, an unreadable key store: fails
///   with [decryptIoErrorCode].
/// * [abandon] while decrypting: fails with [decryptStoppedCode], the
///   output is deleted and the part file kept for resume.
final class VerifyingFileFinisher implements FileFinisher {
  VerifyingFileFinisher({
    required this._paths,
    this._verifier = const IsolateFileVerifier(),
    this._keys,
    this._decryptor = const IsolateFileDecryptor(),
  });

  /// `error_code` after the last allowed mismatch.
  static const mismatchCode = 'verify-failed';

  /// `error_code` when the file could not be read or moved.
  static const ioErrorCode = 'verify-io-error';

  /// `error_code` of a verification stopped by [abandon].
  static const stoppedCode = 'verify-stopped';

  /// `error_code` when the file could not be unlocked: the tag did not
  /// verify, or there is no usable key.
  static const decryptFailedCode = 'decrypt-failed';

  /// `error_code` when decryption could not read or write a file or the
  /// key store.
  static const decryptIoErrorCode = 'decrypt-io-error';

  /// `error_code` of a decryption stopped by [abandon].
  static const decryptStoppedCode = 'decrypt-stopped';

  final DownloadPaths _paths;
  final FileVerifier _verifier;
  final DownloadKeyVault? _keys;
  final FileDecryptor _decryptor;
  final Map<String, Completer<void>> _stops = {};

  @override
  Future<FileStepResult> verify(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    final key = '${entry.id}/${file.ordinal}';
    final part = _paths.partFile(entry.id, file.ordinal);
    final staged = _paths.stagedFileOf(entry, file);
    // A file whose type names no importable format is refused before any
    // work is spent on it.
    if (staged == null) return const FileStepFailed(unsupportedFormatCode);
    // Registered before the first await, so an [abandon] that arrives while
    // the staged-file probe is still running is not lost.
    final stop = _stops[key] = Completer<void>();
    final VerifyOutcome outcome;
    try {
      if (await _alreadyStaged(part, staged)) return const FileStepPassed();
      if (stop.isCompleted) return const FileStepFailed(stoppedCode);
      outcome = await _verifier.check(
        VerifyJob(
          path: part,
          sizeBytes: file.sizeBytes,
          sha256: file.sha256,
          chunkBytes: DownloadLimits.verifyChunkBytes,
        ),
        stop: stop.future,
      );
    } finally {
      if (identical(_stops[key], stop)) _stops.remove(key);
    }
    try {
      switch (outcome) {
        case VerifyOutcome.stopped:
          return const FileStepFailed(stoppedCode);
        case VerifyOutcome.unreadable:
          return const FileStepFailed(ioErrorCode);
        case VerifyOutcome.short ||
            VerifyOutcome.long ||
            VerifyOutcome.hashMismatch:
          await _delete(part);
          return verifyMismatchCount(file.errorCode) <
                  DownloadLimits.maxVerificationRetries
              ? const FileStepDiscard()
              : const FileStepFailed(mismatchCode);
        case VerifyOutcome.match:
          if (entry.encryptionScheme == null) {
            await Directory(File(staged).parent.path).create(recursive: true);
            await File(part).rename(staged);
          }
          return const FileStepPassed();
      }
    } on FileSystemException {
      return const FileStepFailed(ioErrorCode);
    }
  }

  Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }

  /// Whether an earlier run already put the file in place: no part file,
  /// but a staged one.
  static Future<bool> _alreadyStaged(String part, String staged) async =>
      !await File(part).exists() && await File(staged).exists();

  @override
  Future<FileStepResult> decrypt(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    final ordinal = file.ordinal;
    final part = _paths.partFile(entry.id, ordinal);
    final staged = _paths.stagedFileOf(entry, file);
    if (staged == null) return const FileStepFailed(unsupportedFormatCode);
    final temp = _paths.decryptTempFile(staged);
    if (await _alreadyStaged(part, staged)) {
      await _forgetKey(entry, ordinal);
      return const FileStepPassed();
    }
    final id = '${entry.id}/$ordinal';
    final stop = _stops[id] = Completer<void>();
    FileKeyMaterial? material;
    DecryptOutcome outcome;
    try {
      try {
        material = await _keys?.read(entry, ordinal);
      } on Object {
        return const FileStepFailed(decryptIoErrorCode);
      }
      if (material == null ||
          material.scheme.wireName != entry.encryptionScheme) {
        return const FileStepFailed(decryptFailedCode);
      }
      if (stop.isCompleted) return const FileStepFailed(decryptStoppedCode);
      await Directory(File(staged).parent.path).create(recursive: true);
      outcome = await _decryptor.decrypt(
        DecryptJob(inputPath: part, outputPath: temp, material: material),
        stop: stop.future,
      );
    } on FileSystemException {
      outcome = DecryptOutcome.unreadable;
    } finally {
      material?.wipe();
      if (identical(_stops[id], stop)) _stops.remove(id);
    }
    // Abandoned after the worker finished: the manager drops this result,
    // so nothing may move; the part file stays for the next run.
    if (stop.isCompleted) outcome = DecryptOutcome.stopped;
    switch (outcome) {
      case DecryptOutcome.decrypted:
        try {
          await File(temp).rename(staged);
        } on FileSystemException {
          await _deleteQuietly(temp);
          return const FileStepFailed(decryptIoErrorCode);
        }
        try {
          await _delete(part);
        } on FileSystemException {
          // The plain file is in place; a left-over part file is cleanup's.
        }
        await _forgetKey(entry, ordinal);
        return const FileStepPassed();
      case DecryptOutcome.notAuthentic:
        await _deleteQuietly(temp);
        return const FileStepFailed(decryptFailedCode);
      case DecryptOutcome.unreadable:
        await _deleteQuietly(temp);
        return const FileStepFailed(decryptIoErrorCode);
      case DecryptOutcome.stopped:
        await _deleteQuietly(temp);
        return const FileStepFailed(decryptStoppedCode);
    }
  }

  Future<void> _forgetKey(DownloadEntry entry, int ordinal) async {
    try {
      await _keys?.deleteFile(entry, ordinal);
    } on Object {
      // The entry's keys go at hand-off anyway (`DownloadManager`).
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await _delete(path);
    } on FileSystemException {
      // Nothing to remove, or the directory is already gone (cancel).
    }
  }

  @override
  void abandon(String entryId, int ordinal) {
    final stop = _stops.remove('$entryId/$ordinal');
    if (stop != null && !stop.isCompleted) stop.complete();
  }
}
