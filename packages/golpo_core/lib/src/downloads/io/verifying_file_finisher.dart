/// The production [FileFinisher] (add-search-and-downloads task 3.8):
/// verification in a worker isolate. Decryption is task 3.9; until then
/// [decrypt] passes.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../download_limits.dart';
import '../download_manager.dart';
import '../download_models.dart';
import '../file_verification.dart';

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
///   to `DownloadPaths.stagedFile`; encrypted ones stay for decryption.
/// * short, long or wrong hash: the part file is deleted and the file is
///   transferred again, up to [DownloadLimits.maxVerificationRetries] times
///   (counted in the file's `error_code`, see [verifyMismatchCode]); then it
///   fails with [mismatchCode].
/// * unreadable file or failed move: fails with [ioErrorCode], not as a
///   mismatch.
/// * [abandon] stops the worker; the files are left as they are.
final class VerifyingFileFinisher implements FileFinisher {
  VerifyingFileFinisher({
    required this._paths,
    this._verifier = const IsolateFileVerifier(),
  });

  /// `error_code` after the last allowed mismatch.
  static const mismatchCode = 'verify-failed';

  /// `error_code` when the file could not be read or moved.
  static const ioErrorCode = 'verify-io-error';

  /// `error_code` of a verification stopped by [abandon].
  static const stoppedCode = 'verify-stopped';

  final DownloadPaths _paths;
  final FileVerifier _verifier;
  final Map<String, Completer<void>> _stops = {};

  @override
  Future<FileStepResult> verify(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    final key = '${entry.id}/${file.ordinal}';
    final stop = _stops[key] = Completer<void>();
    final part = _paths.partFile(entry.id, file.ordinal);
    final VerifyOutcome outcome;
    try {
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
            final staged = _paths.stagedFile(entry.id, file.ordinal);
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

  /// Pass-through until task 3.9 decrypts.
  @override
  Future<FileStepResult> decrypt(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async => const FileStepPassed();

  @override
  void abandon(String entryId, int ordinal) {
    final stop = _stops.remove('$entryId/$ordinal');
    if (stop != null && !stop.isCompleted) stop.complete();
  }
}
