/// `dart:io` implementations of [FileExistenceChecker].
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../import/import_cancel_token.dart';
import '../book_availability.dart';

Future<ExistenceReport> _run(List<String> paths) async {
  final missing = <String>{};
  for (final path in paths) {
    try {
      if (!await File(path).exists()) missing.add(path);
    } on FileSystemException {
      missing.add(path);
    }
  }
  return ExistenceReport(
    missing: missing,
    workerName: Isolate.current.debugName,
  );
}

/// Checks on the calling isolate with asynchronous `File.exists` calls. Fine
/// for one book; use [IsolateExistenceChecker] for whole-library scans.
final class InProcessExistenceChecker implements FileExistenceChecker {
  const InProcessExistenceChecker();

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    final report = await _run(paths);
    return (cancelToken?.isCancelled ?? false) ? null : report;
  }
}

/// The name of the worker isolate of [IsolateExistenceChecker].
const availabilityIsolateName = 'golpo-availability';

/// Checks every batch in its own short-lived isolate, so the calling isolate
/// only sends the path strings and receives the missing ones. Cancelling
/// kills the worker at once.
final class IsolateExistenceChecker implements FileExistenceChecker {
  const IsolateExistenceChecker();

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    final port = ReceivePort('golpo-availability');
    final done = Completer<ExistenceReport?>();
    port.listen((message) {
      if (done.isCompleted) return;
      switch (message) {
        case ExistenceReport():
          done.complete(message);
        case [final Object? error, final Object? stack]:
          done.completeError(
            StateError('The availability worker failed: $error\n$stack'),
          );
        case null:
          done.completeError(
            StateError('The availability worker exited without a result.'),
          );
      }
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _workerMain,
        (paths, port.sendPort),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: availabilityIsolateName,
      );
      unawaited(
        cancelToken?.whenCancelled.then((_) {
          if (!done.isCompleted) done.complete(null);
        }),
      );
      return await done.future;
    } finally {
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
  }
}

Future<void> _workerMain((List<String>, SendPort) start) async {
  final report = await _run(start.$1);
  Isolate.exit(start.$2, report);
}
