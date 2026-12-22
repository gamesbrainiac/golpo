/// Decrypting a verified part file in a worker isolate (add-search-and-
/// downloads task 3.9; design D9). The ciphers are in
/// `content_decryption.dart`; the manager-facing step is
/// `VerifyingFileFinisher.decrypt`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../content_decryption.dart';
import '../download_keys.dart';
import '../download_limits.dart';

/// What decrypting one file found.
enum DecryptOutcome {
  /// The plain file is complete at `DecryptJob.outputPath` (flushed to
  /// disk); the tag verified for an authenticated scheme.
  decrypted,

  /// The ciphertext is not authentic (GCM tag mismatch or too short); no
  /// output is left.
  notAuthentic,

  /// The input could not be read or the output not written; no output is
  /// left.
  unreadable,

  /// Stopped before it finished; no output is left.
  stopped,
}

/// One file to decrypt. Sendable to an isolate; [toString] hides the key.
final class DecryptJob {
  const DecryptJob({
    required this.inputPath,
    required this.outputPath,
    required this.material,
    this.chunkBytes = DownloadLimits.decryptChunkBytes,
  });

  /// The verified, encrypted part file. Never changed.
  final String inputPath;

  /// The temporary plain file (next to the staged file); replaced if it
  /// exists.
  final String outputPath;

  /// Key and IV; the worker wipes its copy when done.
  final FileKeyMaterial material;

  /// Bytes read per chunk.
  final int chunkBytes;

  @override
  String toString() => 'DecryptJob($inputPath -> $outputPath, $material)';
}

/// Decrypts files.
abstract interface class FileDecryptor {
  /// Decrypts [job]. [stop] completing ends the work early with
  /// [DecryptOutcome.stopped]. Whatever the outcome other than
  /// [DecryptOutcome.decrypted], `outputPath` does not exist afterwards.
  Future<DecryptOutcome> decrypt(DecryptJob job, {Future<void>? stop});
}

/// A [FileDecryptor] that works in its own short-lived isolate, like
/// `IsolateFileVerifier`: when `stop` completes the worker is told to stop
/// between two chunks, and one that has not exited after [stopGrace] is
/// killed (then the output is deleted here).
final class IsolateFileDecryptor implements FileDecryptor {
  const IsolateFileDecryptor({
    this.stopGrace = DownloadLimits.decryptStopGrace,
  });

  final Duration stopGrace;

  @override
  Future<DecryptOutcome> decrypt(DecryptJob job, {Future<void>? stop}) async {
    final port = ReceivePort('golpo-decrypt');
    SendPort? control;
    Isolate? isolate;
    Timer? killTimer;
    var stopped = false;
    void armKill() {
      killTimer ??= Timer(stopGrace, () {
        isolate?.kill(priority: Isolate.immediate);
      });
    }

    void onStop() {
      stopped = true;
      control?.send(_stopMessage);
      armKill();
    }

    unawaited(stop?.then((_) => onStop()));
    var outcome = DecryptOutcome.unreadable;
    try {
      isolate = await Isolate.spawn(
        _decryptMain,
        _Start(job, port.sendPort),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'golpo-decrypt',
      );
      if (stopped) armKill();
      await for (final message in port) {
        switch (message) {
          case SendPort():
            control = message;
            if (stopped) message.send(_stopMessage);
            continue;
          case final DecryptOutcome o:
            outcome = o;
          case null:
            outcome = stopped
                ? DecryptOutcome.stopped
                : DecryptOutcome.unreadable;
          default:
            // An uncaught error: never forward its text (it could hold
            // data), only that it failed.
            outcome = DecryptOutcome.unreadable;
        }
        break;
      }
    } on Object {
      outcome = DecryptOutcome.unreadable;
    } finally {
      killTimer?.cancel();
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
    if (outcome != DecryptOutcome.decrypted) {
      // A killed worker cannot clean up after itself.
      await _deleteQuietly(job.outputPath);
    }
    return outcome;
  }
}

const _stopMessage = 'stop';

final class _Start {
  const _Start(this.job, this.reply);
  final DecryptJob job;
  final SendPort reply;
}

Future<void> _decryptMain(_Start start) async {
  final control = ReceivePort();
  var stopped = false;
  control.listen((message) {
    if (message == _stopMessage) stopped = true;
  });
  start.reply.send(control.sendPort);
  final outcome = await decryptFile(start.job, isStopped: () => stopped);
  control.close();
  Isolate.exit(start.reply, outcome);
}

/// Decrypts [job] in the calling isolate: reads the input in chunks of
/// [DecryptJob.chunkBytes], writes the plain bytes to
/// [DecryptJob.outputPath], and flushes it to disk only after the cipher
/// finished (for GCM: after the tag verified). On any other outcome the
/// output is deleted. [isStopped] is read between chunks. The job's key
/// material is wiped before this returns.
Future<DecryptOutcome> decryptFile(
  DecryptJob job, {
  bool Function()? isStopped,
}) async {
  RandomAccessFile? input;
  RandomAccessFile? output;
  ChunkDecryptor? cipher;
  var outcome = DecryptOutcome.unreadable;
  try {
    cipher = await ChunkDecryptor.open(job.material);
    job.material.wipe();
    input = await File(job.inputPath).open();
    output = await File(job.outputPath).open(mode: FileMode.write);
    outcome = await _run(input, output, cipher, job.chunkBytes, isStopped);
    if (outcome == DecryptOutcome.decrypted) await output.flush();
  } on FileSystemException {
    outcome = DecryptOutcome.unreadable;
  } on ContentAuthenticationFailed {
    outcome = DecryptOutcome.notAuthentic;
  } finally {
    cipher?.wipe();
    job.material.wipe();
    await _closeQuietly(input);
    await _closeQuietly(output);
    if (outcome != DecryptOutcome.decrypted) {
      await _deleteQuietly(job.outputPath);
    }
  }
  return outcome;
}

Future<DecryptOutcome> _run(
  RandomAccessFile input,
  RandomAccessFile output,
  ChunkDecryptor cipher,
  int chunkBytes,
  bool Function()? isStopped,
) async {
  while (true) {
    if (isStopped?.call() ?? false) return DecryptOutcome.stopped;
    final chunk = await input.read(chunkBytes);
    if (chunk.isEmpty) break;
    final plain = cipher.update(chunk);
    if (plain.isNotEmpty) await output.writeFrom(plain);
  }
  if (isStopped?.call() ?? false) return DecryptOutcome.stopped;
  final last = cipher.finish();
  if (last.isNotEmpty) await output.writeFrom(last);
  return DecryptOutcome.decrypted;
}

Future<void> _closeQuietly(RandomAccessFile? file) async {
  try {
    await file?.close();
  } on FileSystemException {
    // Closing an already broken file.
  }
}

Future<void> _deleteQuietly(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // Already gone, or never created.
  }
}
