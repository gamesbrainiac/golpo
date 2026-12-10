/// Messages between the main isolate and a plugin worker isolate (design
/// D3).
///
/// Every message is a JSON-shaped map `{ "t": type, "id": n, ... }` of
/// primitives (plus the worker's `SendPort` in [WorkerHello]), so messages can
/// be logged and fuzzed. `id` correlates a reply with its request and is
/// unique per worker. Task 2.5 defines `load`, a minimal synchronous `call`
/// and `dispose` (main to worker) and `hello`, `result`, `error` and
/// `disposed` (worker to main). Task 2.6 adds `host`, `hostResult`,
/// `hostError`, `cancel` and `log` as further subclasses with their own [t]
/// values (reserved in [MessageType]) and extends [CallRequest] with
/// deadlines; existing types do not change shape.
library;

import 'dart:isolate';

import 'package:golpo_core/golpo_core.dart';

import 'runtime_errors.dart';

/// The `t` values. Those marked "task 2.6" are reserved and not sent yet.
abstract final class MessageType {
  static const hello = 'hello';
  static const load = 'load';
  static const call = 'call';
  static const dispose = 'dispose';
  static const result = 'result';
  static const error = 'error';
  static const disposed = 'disposed';

  /// Task 2.6: worker asks the main isolate for a host service.
  static const host = 'host';

  /// Task 2.6: main isolate resolves or rejects a pending host promise.
  static const hostResult = 'hostResult';
  static const hostError = 'hostError';

  /// Task 2.6/2.7: main isolate cancels a call.
  static const cancel = 'cancel';

  /// Task 2.6: a structured log entry from the plugin.
  static const log = 'log';
}

/// A message on the wire.
typedef WireMessage = Map<String, Object?>;

/// Limits a worker creates its sandbox with (defaults: `policy.dart`).
final class SandboxLimits {
  const SandboxLimits({
    required this.memoryBytes,
    required this.stackBytes,
    required this.cpuBudget,
  });

  final int memoryBytes;
  final int stackBytes;

  /// CPU budget of the bundle evaluation, and of each minimal call.
  final Duration cpuBudget;
}

/// Base of all protocol messages.
sealed class WorkerMessage {
  const WorkerMessage(this.id);

  /// Correlation id (0 for [WorkerHello]).
  final int id;

  String get type;

  WireMessage toWire() => {'t': type, 'id': id, ..._fields()};

  WireMessage _fields();

  /// Decodes [wire]; throws [FormatException] for anything unknown or
  /// malformed (task 2.6 adds its types here).
  static WorkerMessage fromWire(Object? wire) {
    if (wire is! Map<String, Object?>) {
      throw const FormatException('not a protocol message');
    }
    final id = wire['id'];
    if (id is! int) throw const FormatException('missing id');
    T field<T>(String name) {
      final v = wire[name];
      if (v is! T) throw FormatException('bad field $name');
      return v;
    }

    return switch (wire['t']) {
      MessageType.hello => WorkerHello(field<SendPort>('port')),
      MessageType.load => LoadRequest(
        id,
        bundlePath: field<String>('bundlePath'),
        expectedSha256: field<String>('sha256'),
        entryPoints: field<List<Object?>>('entryPoints').cast<String>(),
        limits: SandboxLimits(
          memoryBytes: field<int>('memoryBytes'),
          stackBytes: field<int>('stackBytes'),
          cpuBudget: Duration(microseconds: field<int>('cpuBudgetUs')),
        ),
        cancelFlagAddress: field<int>('cancelFlag'),
      ),
      MessageType.call => CallRequest(
        id,
        entryPoint: field<String>('entryPoint'),
        argsJson: field<String>('args'),
      ),
      MessageType.dispose => DisposeRequest(id),
      MessageType.result => ResultReply(id, json: field<String?>('json')),
      MessageType.error => ErrorReply._fromWire(id, wire),
      MessageType.disposed => DisposedReply(id, freed: field<bool>('freed')),
      _ => throw const FormatException('unknown message type'),
    };
  }
}

/// Worker to main, first message: where to send requests.
final class WorkerHello extends WorkerMessage {
  const WorkerHello(this.port) : super(0);

  final SendPort port;

  @override
  String get type => MessageType.hello;

  @override
  WireMessage _fields() => {'port': port};
}

/// Main to worker: read the bundle at [bundlePath], check its SHA-256
/// against [expectedSha256], create the sandbox under [limits], evaluate the
/// bundle once and check that every one of [entryPoints] is a function.
/// [cancelFlagAddress] is the native int32 cancel flag the main isolate owns
/// (design D4: native memory shared across isolates); it outlives the worker.
final class LoadRequest extends WorkerMessage {
  const LoadRequest(
    super.id, {
    required this.bundlePath,
    required this.expectedSha256,
    required this.entryPoints,
    required this.limits,
    required this.cancelFlagAddress,
  });

  final String bundlePath;
  final String expectedSha256;
  final List<String> entryPoints;
  final SandboxLimits limits;
  final int cancelFlagAddress;

  @override
  String get type => MessageType.load;

  @override
  WireMessage _fields() => {
    'bundlePath': bundlePath,
    'sha256': expectedSha256,
    'entryPoints': entryPoints,
    'memoryBytes': limits.memoryBytes,
    'stackBytes': limits.stackBytes,
    'cpuBudgetUs': limits.cpuBudget.inMicroseconds,
    'cancelFlag': cancelFlagAddress,
  };
}

/// Main to worker: call [entryPoint] with the JSON array [argsJson].
/// Minimal in task 2.5 (runs to completion in the worker, pumping only the
/// plugin's own promise jobs); task 2.6 adds the call id for host requests
/// and deadlines.
final class CallRequest extends WorkerMessage {
  const CallRequest(
    super.id, {
    required this.entryPoint,
    required this.argsJson,
  });

  final String entryPoint;
  final String argsJson;

  @override
  String get type => MessageType.call;

  @override
  WireMessage _fields() => {'entryPoint': entryPoint, 'args': argsJson};
}

/// Main to worker: free the sandbox and exit. The worker answers with
/// [DisposedReply] as its last message (`Isolate.exit`).
final class DisposeRequest extends WorkerMessage {
  const DisposeRequest(super.id);

  @override
  String get type => MessageType.dispose;

  @override
  WireMessage _fields() => const {};
}

/// Worker to main: the request [id] succeeded; [json] is the serialised
/// value (null for a load or an undefined result).
final class ResultReply extends WorkerMessage {
  const ResultReply(super.id, {this.json});

  final String? json;

  @override
  String get type => MessageType.result;

  @override
  WireMessage _fields() => {'json': json};
}

/// Worker to main: the request [id] failed with [error]. [fatal] means the
/// worker has freed its sandbox (load failed, or a fault that must never be
/// resumed, design D4): the runtime is gone.
final class ErrorReply extends WorkerMessage {
  const ErrorReply(super.id, this.error, {required this.fatal});

  factory ErrorReply._fromWire(int id, WireMessage wire) {
    final fatal = wire['fatal'];
    final message = wire['message'];
    final entryPoint = wire['entryPoint'];
    if (fatal is! bool || message is! String || entryPoint is! String?) {
      throw const FormatException('bad error message');
    }
    final PluginRuntimeException error;
    switch (wire['kind']) {
      case 'fault':
        final reason = PluginFaultReason.fromWireName('${wire['reason']}');
        if (reason == null) throw const FormatException('bad fault reason');
        error = PluginFault(reason, entryPoint: entryPoint, message: message);
      case 'damaged':
        final code = PackageErrorCode.fromCode('${wire['code']}');
        if (code == null) throw const FormatException('bad package code');
        error = PluginDamaged(PackageError(code, detail: message));
      default:
        throw const FormatException('bad error kind');
    }
    return ErrorReply(id, error, fatal: fatal);
  }

  /// A [PluginFault] or [PluginDamaged].
  final PluginRuntimeException error;
  final bool fatal;

  @override
  String get type => MessageType.error;

  @override
  WireMessage _fields() => {
    'fatal': fatal,
    ...switch (error) {
      PluginFault(:final reason, :final entryPoint, :final message) => {
        'kind': 'fault',
        'reason': reason.wireName,
        'entryPoint': entryPoint,
        'message': message,
      },
      PluginDamaged(error: final e) => {
        'kind': 'damaged',
        'code': e.codeName,
        'entryPoint': null,
        'message': e.detail,
      },
      _ => throw ArgumentError.value(error, 'error', 'not sent by a worker'),
    },
  };
}

/// Worker to main, last message: the sandbox was released ([freed] is
/// whether `golpo_qjs_sandbox_free` returned OK, or no sandbox existed).
final class DisposedReply extends WorkerMessage {
  const DisposedReply(super.id, {required this.freed});

  final bool freed;

  @override
  String get type => MessageType.disposed;

  @override
  WireMessage _fields() => {'freed': freed};
}
