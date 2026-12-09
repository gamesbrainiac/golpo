/// Runs chunked copies in a worker isolate.
library;

import 'dart:async';
import 'dart:isolate';

import '../chunked_copy.dart';
import '../import_cancel_token.dart';
import '../import_file_system.dart';
import 'io_import_file_system.dart';

/// Creates the file system a worker isolate copies with. Must be a top-level
/// or static function (or constructor tear-off) so it can cross isolates.
typedef ImportFileSystemFactory = ImportFileSystem Function();

ImportFileSystem _ioFileSystem() => const IoImportFileSystem();

/// A [CopyEngine] that runs every copy in its own short-lived isolate, so the
/// calling (UI) isolate only receives a few progress messages and the
/// outcome.
///
/// The worker runs [runCopyJob], the same code as [InProcessCopyEngine].
/// Progress is throttled inside the worker (at most one message per
/// [CopyJob.progressInterval]). Cancelling sends a message the worker reads
/// between two chunks, so the copy stops within one chunk and deletes its
/// temp file before the isolate exits.
final class IsolateCopyEngine implements CopyEngine {
  const IsolateCopyEngine({ImportFileSystemFactory? fileSystem})
    : _factory = fileSystem ?? _ioFileSystem;

  final ImportFileSystemFactory _factory;

  @override
  Future<CopyResult> copy(
    CopyJob job, {
    required ImportCancelToken cancelToken,
    void Function(int bytesCopied)? onProgress,
  }) async {
    final port = ReceivePort('golpo-import-copy');
    SendPort? control;
    final cancelSub = cancelToken.whenCancelled.asStream().listen((_) {
      control?.send(_cancelMessage);
    });
    try {
      await Isolate.spawn(
        _workerMain,
        _WorkerStart(job, port.sendPort, _factory),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'golpo-import-copy',
      );
      await for (final message in port) {
        switch (message) {
          case SendPort():
            control = message;
            if (cancelToken.isCancelled) message.send(_cancelMessage);
          case _ProgressMessage(:final bytes):
            onProgress?.call(bytes);
          case _DoneMessage(:final result):
            return result;
          case [final Object? error, final Object? stack]:
            return CopyFailed(
              error: ImportIoException(
                ImportIoErrorKind.other,
                'The copy worker failed: $error\n$stack',
              ),
              duringRead: false,
            );
          case null:
            return const CopyFailed(
              error: ImportIoException(
                ImportIoErrorKind.other,
                'The copy worker exited without a result.',
              ),
              duringRead: false,
            );
        }
      }
      throw StateError('unreachable: the port closed early');
    } finally {
      await cancelSub.cancel();
      port.close();
    }
  }
}

const _cancelMessage = 'cancel';

final class _WorkerStart {
  const _WorkerStart(this.job, this.reply, this.factory);
  final CopyJob job;
  final SendPort reply;
  final ImportFileSystemFactory factory;
}

final class _ProgressMessage {
  const _ProgressMessage(this.bytes);
  final int bytes;
}

final class _DoneMessage {
  const _DoneMessage(this.result);
  final CopyResult result;
}

Future<void> _workerMain(_WorkerStart start) async {
  final control = ReceivePort();
  var cancelled = false;
  control.listen((message) {
    if (message == _cancelMessage) cancelled = true;
  });
  start.reply.send(control.sendPort);
  final result = await runCopyJob(
    start.factory(),
    start.job,
    isCancelled: () => cancelled,
    onProgress: (bytes) => start.reply.send(_ProgressMessage(bytes)),
  );
  control.close();
  Isolate.exit(start.reply, _DoneMessage(result));
}
