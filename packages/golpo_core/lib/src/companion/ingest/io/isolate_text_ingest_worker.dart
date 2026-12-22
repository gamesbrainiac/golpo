/// Runs the companion text ingest stages in a worker isolate (add-companion-
/// texts design D2).
library;

import 'dart:async';
import 'dart:isolate';

import '../../../../library/import/import_cancel_token.dart';
import '../../../../library/import/import_file_system.dart';
import '../../../../library/import/io/io_import_file_system.dart';
import '../../../../library/import/io/io_zip_inflater.dart';
import '../../../../library/import/io/isolate_copy_engine.dart'
    show ImportFileSystemFactory;
import '../../../../library/import/zip_import.dart' show ZipInflaterFactory;
import '../ingest_prepare.dart';
import '../text_converter.dart';
import '../text_converter_registry.dart';

ImportFileSystem _ioFileSystem() => const IoImportFileSystem();

/// A [TextIngestWorker] that runs every ingest in its own short-lived
/// isolate, so sniffing, validation and conversion of a hostile or huge book
/// never block the calling (UI) isolate.
///
/// The worker runs [runTextPrepareJob], the same code as
/// [InProcessTextIngestWorker]. Copy progress is throttled inside the
/// worker. Cancelling sends a message the worker reads between two chunks
/// and that the converter sees through its `isCancelled`; if the worker does
/// not answer within [cancelGrace] after a cancel (a converter stuck in a
/// loop), the isolate is killed and the ingest ends as cancelled. The
/// pipeline deletes the staging directory either way.
final class IsolateTextIngestWorker implements TextIngestWorker {
  const IsolateTextIngestWorker({
    required this.converter,
    ImportFileSystemFactory? fileSystem,
    this.inflater = createIoZipInflater,
    this.cancelGrace = const Duration(seconds: 5),
  }) : _factory = fileSystem;

  /// The production worker: EPUB, MOBI and TXT converters registered by
  /// format ([productionTextConverter]).
  const IsolateTextIngestWorker.production({
    this.cancelGrace = const Duration(seconds: 5),
  }) : converter = productionTextConverter,
       inflater = createIoZipInflater,
       _factory = null;

  /// Creates the converter inside the worker; must be sendable (a top-level
  /// or static function).
  final TextConverterFactory converter;

  /// The inflater the archive guard uses inside the worker.
  final ZipInflaterFactory inflater;

  /// How long a cancelled worker may take to stop before it is killed.
  final Duration cancelGrace;

  final ImportFileSystemFactory? _factory;

  @override
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) async {
    final port = ReceivePort('golpo-text-ingest');
    SendPort? control;
    Isolate? isolate;
    Timer? killTimer;
    var lastStage = TextIngestStage.copying;
    final cancelSub = cancelToken.whenCancelled.asStream().listen((_) {
      control?.send(_cancelMessage);
      killTimer ??= Timer(cancelGrace, () {
        isolate?.kill(priority: Isolate.immediate);
      });
    });
    try {
      isolate = await Isolate.spawn(
        _workerMain,
        _WorkerStart(
          job,
          port.sendPort,
          _factory ?? _ioFileSystem,
          inflater,
          converter,
        ),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'golpo-text-ingest',
      );
      if (cancelToken.isCancelled) {
        killTimer ??= Timer(cancelGrace, () {
          isolate?.kill(priority: Isolate.immediate);
        });
      }
      await for (final message in port) {
        switch (message) {
          case SendPort():
            control = message;
            if (cancelToken.isCancelled) message.send(_cancelMessage);
          case final TextIngestProgress progress:
            lastStage = progress.stage;
            onProgress?.call(progress);
          case _DoneMessage(:final result):
            return result;
          case [final Object? error, final Object? stack]:
            return TextPrepareFailed(
              lastStage,
              'The ingest worker failed: $error\n$stack',
            );
          case null:
            return cancelToken.isCancelled
                ? TextPrepareCancelled(lastStage)
                : TextPrepareFailed(
                    lastStage,
                    'The ingest worker exited without a result.',
                  );
        }
      }
      throw StateError('unreachable: the port closed early');
    } finally {
      killTimer?.cancel();
      await cancelSub.cancel();
      port.close();
    }
  }
}

const _cancelMessage = 'cancel';

final class _WorkerStart {
  const _WorkerStart(
    this.job,
    this.reply,
    this.fileSystem,
    this.inflater,
    this.converter,
  );
  final TextPrepareJob job;
  final SendPort reply;
  final ImportFileSystemFactory fileSystem;
  final ZipInflaterFactory inflater;
  final TextConverterFactory converter;
}

final class _DoneMessage {
  const _DoneMessage(this.result);
  final TextPrepareResult result;
}

Future<void> _workerMain(_WorkerStart start) async {
  final control = ReceivePort();
  var cancelled = false;
  control.listen((message) {
    if (message == _cancelMessage) cancelled = true;
  });
  start.reply.send(control.sendPort);
  final result = await runTextPrepareJob(
    start.job,
    fileSystem: start.fileSystem(),
    inflater: start.inflater,
    converter: start.converter(),
    isCancelled: () => cancelled,
    onProgress: start.reply.send,
  );
  control.close();
  Isolate.exit(start.reply, _DoneMessage(result));
}
