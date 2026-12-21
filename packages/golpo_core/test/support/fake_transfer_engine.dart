import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

/// A [TransferEngine] for manager tests: nothing is fetched. Tests drive it
/// with [emit] (or the helpers), or set [autoComplete] to finish every
/// transfer at once.
final class FakeTransferEngine implements TransferEngine {
  FakeTransferEngine({this.autoComplete = false});

  /// When true, each started transfer reports [TransferCompleted] for its
  /// expected size on a microtask.
  bool autoComplete;

  final _controller = StreamController<TransferEvent>.broadcast(sync: true);

  /// Every request given to [start], in order.
  final List<TransferRequest> started = [];

  /// Runs inside every [start] once the request is recorded and before
  /// `start` returns (a test reads the store here, or emits an event from
  /// inside `start`).
  FutureOr<void> Function(TransferRequest request)? beforeStart;

  /// Ids paused, in order.
  final List<String> paused = [];

  /// Ids cancelled, in order.
  final List<String> cancelled = [];

  final Map<String, TransferRequest> _running = {};

  /// Ids of transfers started and not yet stopped or finished.
  Set<String> get running => Set.unmodifiable(_running.keys);

  @override
  Stream<TransferEvent> get events => _controller.stream;

  @override
  Future<void> start(TransferRequest request) async {
    if (_running.containsKey(request.id)) {
      throw StateError('transfer ${request.id} is already running');
    }
    started.add(request);
    _running[request.id] = request;
    await beforeStart?.call(request);
    if (autoComplete) {
      scheduleMicrotask(() => complete(request.id));
    }
  }

  @override
  Future<void> pause(String id) async {
    if (_running.remove(id) != null) paused.add(id);
  }

  @override
  Future<void> cancel(String id) async {
    if (_running.remove(id) != null) cancelled.add(id);
  }

  /// Delivers [event]; a completion or failure ends the transfer.
  void emit(TransferEvent event) {
    if (event is TransferCompleted || event is TransferFailed) {
      _running.remove(event.id);
    }
    _controller.add(event);
  }

  /// Reports [bytesDone] for [id].
  void progress(String id, int bytesDone) =>
      emit(TransferProgress(id, bytesDone: bytesDone));

  /// Reports [id] complete with its expected size (or [bytes]).
  void complete(String id, {int? bytes}) {
    final request = _running[id];
    emit(TransferCompleted(id, bytes: bytes ?? request?.expectedBytes ?? 0));
  }

  /// Reports [id] failed with [kind].
  void fail(String id, TransferFailureKind kind) =>
      emit(TransferFailed(id, kind));

  /// Closes the event stream.
  Future<void> dispose() => _controller.close();
}
