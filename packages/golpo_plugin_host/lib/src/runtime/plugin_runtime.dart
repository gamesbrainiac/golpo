/// The main-isolate side of one plugin's runtime: the lifecycle state
/// machine (plugin-sandbox spec, "Deterministic lifecycle") over a worker
/// isolate (`plugin_worker.dart`).
///
/// Seams for later tasks: 2.6 replaces the minimal [PluginRuntime.call] with
/// the full protocol (host requests, promise bridging); 2.7 adds the
/// watchdog, which interrupts through the connection's shared cancel flag
/// and recreates the runtime with [PluginRuntime.unload] and
/// [PluginRuntime.load]; 2.8 queues calls in front of [PluginRuntime.call]
/// and decides when to [PluginRuntime.suspend]; 2.9 calls
/// [PluginRuntime.unload] for idle and least-recently-used runtimes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:golpo_core/golpo_core.dart';

import '../native/quickjs_bindings.dart';
import '../policy.dart';
import 'plugin_worker.dart';
import 'runtime_errors.dart';
import 'runtime_state.dart';
import 'worker_protocol.dart';

/// What a runtime loads: the installed plugin's verified facts.
final class PluginBundle {
  const PluginBundle({
    required this.pluginId,
    required this.capabilities,
    required this.bundlePath,
    required this.sha256,
  });

  /// The verified manifest id.
  final String pluginId;

  /// The declared capabilities; each one's entry points must exist.
  final Set<PluginCapability> capabilities;

  /// The stored bundle file (`plugins/<id>/<version>/<bundle>`, design D6).
  final String bundlePath;

  /// Lowercase hex SHA-256 recorded at install (the verified manifest's
  /// `bundle.sha256`); the bundle is re-hashed against it on every load.
  final String sha256;
}

/// The default sandbox limits, from `policy.dart`.
const defaultSandboxLimits = SandboxLimits(
  memoryBytes: pluginHeapLimitBytes,
  stackBytes: pluginStackLimitBytes,
  cpuBudget: pluginCpuBudget,
);

/// One plugin's runtime slot. Create one per installed plugin; it starts
/// [PluginRuntimeState.unloaded].
///
/// Operations that are not allowed in the current state fail with
/// [IllegalTransition] (or [PluginRuntimeDisposed] once disposed) and change
/// nothing. Every returned future completes, with a value or a
/// [PluginRuntimeException], also when the worker dies or the runtime is
/// disposed meanwhile.
final class PluginRuntime {
  PluginRuntime(
    this.bundle, {
    this.limits = defaultSandboxLimits,
    this.exitGrace = pluginWorkerExitGrace,
  }) : entryPoints = requiredEntryPoints(bundle.capabilities);

  final PluginBundle bundle;

  /// The limits each runtime is created with.
  final SandboxLimits limits;

  /// How long a worker asked to exit may take before it is killed.
  final Duration exitGrace;

  /// The entry points every load checks, from the declared capabilities.
  final List<String> entryPoints;

  PluginRuntimeState _state = PluginRuntimeState.unloaded;
  final _states = StreamController<PluginRuntimeState>.broadcast();
  _WorkerConnection? _worker;
  PluginRuntimeException? _lastFailure;
  int _nextId = 1;

  /// The current state.
  PluginRuntimeState get state => _state;

  /// Every state change, in order (for the management UI); [state] is
  /// always current, events arrive asynchronously. Closes after [PluginRuntimeState.disposed].
  Stream<PluginRuntimeState> get states => _states.stream;

  /// Why the last load failed or the runtime was lost ([PluginFault] or
  /// [PluginDamaged]); cleared by a successful load. A [PluginDamaged] here
  /// marks the plugin `damaged` and offers reinstall.
  PluginRuntimeException? get lastFailure => _lastFailure;

  /// The current worker isolate, if one is running (tests use it to observe
  /// that the isolate exits).
  Isolate? get workerIsolate => _worker?.isolate;

  void _moveTo(PluginRuntimeState to) {
    if (!_state.canMoveTo(to)) {
      // Every internal transition is in the table; reaching this is a host
      // bug, never a plugin's doing.
      throw StateError('illegal internal transition $_state -> $to');
    }
    _state = to;
    _states.add(to);
    if (to == PluginRuntimeState.disposed) unawaited(_states.close());
  }

  void _require(Set<PluginRuntimeState> from, String operation) {
    if (_state == PluginRuntimeState.disposed) {
      throw const PluginRuntimeDisposed();
    }
    if (!from.contains(_state)) throw IllegalTransition(_state, operation);
  }

  /// Drops the current worker after it lost its runtime and moves to
  /// unloaded, recording [failure].
  void _lose(_WorkerConnection conn, PluginRuntimeException failure) {
    _lastFailure = failure;
    _worker = null;
    unawaited(conn.close());
    _moveTo(PluginRuntimeState.unloaded);
  }

  /// unloaded -> loading -> ready. On failure the state returns to
  /// unloaded, [lastFailure] records the error and the same error is thrown:
  /// [PluginDamaged] (hash mismatch, unreadable bundle: nothing evaluated)
  /// or [PluginFault] (evaluation fault, missing entry point, worker died).
  /// [PluginRuntimeDisposed] when disposed before or during the load.
  Future<void> load() async {
    _require(const {PluginRuntimeState.unloaded}, 'load');
    _moveTo(PluginRuntimeState.loading);
    final conn = _WorkerConnection(exitGrace, _onWorkerLost);
    _worker = conn;
    try {
      await conn.start(bundle.pluginId);
      final reply = await conn.request(
        LoadRequest(
          _nextId++,
          bundlePath: bundle.bundlePath,
          expectedSha256: bundle.sha256,
          entryPoints: entryPoints,
          limits: limits,
          cancelFlagAddress: conn.cancelFlag.address,
        ),
      );
      if (!identical(_worker, conn)) throw const PluginRuntimeDisposed();
      if (reply is ErrorReply) throw reply.error;
      if (reply is! ResultReply) {
        throw PluginFault(
          PluginFaultReason.runtimeError,
          message: 'unexpected ${reply.type} reply to load',
        );
      }
      _lastFailure = null;
      _moveTo(PluginRuntimeState.ready);
    } on PluginRuntimeException catch (e) {
      if (identical(_worker, conn)) _lose(conn, e);
      // Otherwise disposed, or the worker died: already torn down there.
      if (_state == PluginRuntimeState.disposed) {
        throw const PluginRuntimeDisposed();
      }
      rethrow;
    }
  }

  /// Minimal synchronous call (task 2.5; task 2.6 replaces it): ready ->
  /// busy -> ready, or busy -> unloaded when the call faulted in a way that
  /// freed the runtime (CPU, memory, stack) or the worker died. Returns the
  /// decoded JSON result. [entryPoint] must be one of [entryPoints]
  /// ([ArgumentError] otherwise; capability gating proper is the gateway's).
  Future<Object?> call(
    String entryPoint, [
    List<Object?> args = const [],
  ]) async {
    if (!entryPoints.contains(entryPoint)) {
      throw ArgumentError.value(entryPoint, 'entryPoint', 'not declared');
    }
    _require(const {PluginRuntimeState.ready}, 'call');
    final conn = _worker!;
    _moveTo(PluginRuntimeState.busy);
    final WorkerMessage reply;
    try {
      reply = await conn.request(
        CallRequest(
          _nextId++,
          entryPoint: entryPoint,
          argsJson: jsonEncode(args),
        ),
      );
    } on PluginRuntimeException {
      if (_state == PluginRuntimeState.disposed) {
        throw const PluginRuntimeDisposed();
      }
      rethrow;
    }
    if (!identical(_worker, conn)) throw const PluginRuntimeDisposed();
    switch (reply) {
      case ResultReply(:final json):
        _moveTo(PluginRuntimeState.ready);
        return json == null ? null : jsonDecode(json);
      case ErrorReply(:final error, fatal: true):
        _lose(conn, error);
        throw error;
      case ErrorReply(:final error):
        _moveTo(PluginRuntimeState.ready);
        throw error;
      default:
        final error = PluginFault(
          PluginFaultReason.runtimeError,
          entryPoint: entryPoint,
          message: 'unexpected ${reply.type} reply to call',
        );
        _lose(conn, error);
        throw error;
    }
  }

  /// ready -> unloaded: disposes of the runtime and its worker (idle unload
  /// and LRU, task 2.9). Completes when the worker has exited, with whether
  /// it confirmed that its native runtime was freed.
  Future<bool> unload() async {
    _require(const {PluginRuntimeState.ready}, 'unload');
    final conn = _worker!;
    _worker = null;
    _moveTo(PluginRuntimeState.unloaded);
    return conn.close();
  }

  /// unloaded or ready -> suspended: stops routing calls and frees the
  /// runtime (task 2.8 decides when; it suspends after the faulting call
  /// ended, so loading and busy are refused). Completes when the worker, if
  /// any, has exited.
  Future<void> suspend() async {
    _require(const {
      PluginRuntimeState.unloaded,
      PluginRuntimeState.ready,
    }, 'suspend');
    final conn = _worker;
    _worker = null;
    _moveTo(PluginRuntimeState.suspended);
    await conn?.close();
  }

  /// suspended -> unloaded: the user re-enabled the plugin; the next load
  /// starts a fresh runtime. Throws [IllegalTransition] from other states.
  void resume() {
    _require(const {PluginRuntimeState.suspended}, 'resume');
    _moveTo(PluginRuntimeState.unloaded);
  }

  /// Any state -> disposed, idempotently: a pending load or call completes
  /// with [PluginRuntimeDisposed], running plugin code is interrupted
  /// through the cancel flag, and the worker frees its runtime and exits.
  /// Completes when the worker (if any) has exited, with whether it
  /// confirmed that its native runtime was freed (true when there was none).
  Future<bool> dispose() {
    final conn = _worker;
    _worker = null;
    if (_state != PluginRuntimeState.disposed) {
      _moveTo(PluginRuntimeState.disposed);
    }
    return conn?.close() ?? Future.value(true);
  }

  /// The worker died without being asked to (uncaught error, isolate exit).
  void _onWorkerLost(_WorkerConnection conn, String why) {
    if (!identical(_worker, conn)) return;
    // A pending load or call fails through the connection; only the state
    // moves here.
    _lose(conn, PluginFault(PluginFaultReason.runtimeError, message: why));
  }
}

/// One worker isolate and its ports. Owns the native cancel flag, which is
/// freed only after the isolate has exited (no code that could read it
/// runs any more).
final class _WorkerConnection {
  _WorkerConnection(this._exitGrace, this._onLost);

  /// Id of the dispose request (requests count from 1).
  static const _disposeId = 0;

  final Duration _exitGrace;
  final void Function(_WorkerConnection, String) _onLost;

  final cancelFlag = calloc<Int32>();
  final _inbox = ReceivePort('plugin runtime');
  final _toWorker = Completer<SendPort>();
  final _exited = Completer<bool>();
  final _pending = <int, Completer<WorkerMessage>>{};
  Isolate? isolate;
  bool _closing = false;
  bool _freed = false;

  Future<void> start(String pluginId) async {
    // The handshake may fail with nobody awaiting it.
    unawaited(_toWorker.future.then<void>((_) {}, onError: (Object _) {}));
    _inbox.listen(_onMessage);
    try {
      isolate = await Isolate.spawn(
        pluginWorkerMain,
        _inbox.sendPort,
        onExit: _inbox.sendPort,
        onError: _inbox.sendPort,
        debugName: 'plugin $pluginId',
      );
    } on Object catch (e) {
      final fault = PluginFault(
        PluginFaultReason.runtimeError,
        message: 'the worker could not start: $e',
      );
      _failPending(fault);
      _finish();
      throw fault;
    }
    if (_closing) {
      isolate!.kill(priority: Isolate.immediate);
      throw const PluginRuntimeDisposed();
    }
    await _toWorker.future;
  }

  /// Sends [request]; completes with its reply, or with a
  /// [PluginRuntimeException] when the worker goes away first.
  Future<WorkerMessage> request(WorkerMessage request) {
    if (_closing || _exited.isCompleted) {
      return Future.error(const PluginRuntimeDisposed());
    }
    final c = Completer<WorkerMessage>();
    _pending[request.id] = c;
    unawaited(
      _toWorker.future.then(
        (p) => p.send(request.toWire()),
        onError: (Object _) {},
      ),
    );
    return c.future;
  }

  void _onMessage(Object? message) {
    if (message == null) {
      // onExit: always the worker's last event.
      _died('the worker exited');
      _finish();
      return;
    }
    if (message is List<Object?>) {
      // onError ([error, stack]); the isolate exits next (errors are fatal).
      _died('the worker failed: ${message.first}');
      return;
    }
    final WorkerMessage msg;
    try {
      msg = WorkerMessage.fromWire(message);
    } on FormatException catch (e) {
      _died('protocol violation: ${e.message}');
      isolate?.kill(priority: Isolate.immediate);
      return;
    }
    switch (msg) {
      case WorkerHello(:final port):
        if (_toWorker.isCompleted) return;
        _toWorker.complete(port);
        if (_closing) port.send(const DisposeRequest(_disposeId).toWire());
      case DisposedReply(:final freed):
        _freed = freed;
      default:
        _pending.remove(msg.id)?.complete(msg);
    }
  }

  /// Fails every pending request with [error]; with [handshake] also the
  /// wait for the worker's port (only once the worker can no longer send it:
  /// a closing worker still gets its dispose request when its hello comes).
  void _failPending(PluginRuntimeException error, {bool handshake = true}) {
    final pending = [..._pending.values];
    _pending.clear();
    for (final c in pending) {
      c.completeError(error);
    }
    if (handshake && !_toWorker.isCompleted) _toWorker.completeError(error);
  }

  /// The worker is gone or going: nothing pending may wait for it.
  void _died(String why) {
    if (_closing) {
      _failPending(const PluginRuntimeDisposed());
      return;
    }
    _failPending(PluginFault(PluginFaultReason.runtimeError, message: why));
    _onLost(this, why);
  }

  void _finish() {
    if (_exited.isCompleted) return;
    _inbox.close();
    calloc.free(cancelFlag);
    _exited.complete(_freed);
  }

  /// Tears the worker down: interrupts running code through the cancel flag,
  /// asks the worker to free its sandbox and exit, and kills it after the
  /// grace period. Completes when the isolate has exited, with whether the
  /// worker confirmed that its native runtime was freed. Idempotent.
  Future<bool> close() {
    if (_closing || _exited.isCompleted) return _exited.future;
    _closing = true;
    golpo_qjs_flag_store(cancelFlag, 1);
    _failPending(const PluginRuntimeDisposed(), handshake: false);
    if (_toWorker.isCompleted) {
      unawaited(
        _toWorker.future.then(
          (p) => p.send(const DisposeRequest(_disposeId).toWire()),
          onError: (Object _) {},
        ),
      );
    }
    // A worker stuck in native code is killed once it returns from it (task
    // 2.7 abandons workers that never return).
    final grace = Timer(_exitGrace, () {
      isolate?.kill(priority: Isolate.immediate);
    });
    return _exited.future.whenComplete(grace.cancel);
  }
}
