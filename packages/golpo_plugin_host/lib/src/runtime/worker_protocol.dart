/// Messages between the main isolate and a plugin worker isolate (design
/// D3).
///
/// Every message is a JSON-shaped map `{ "t": type, "id": n, ... }` of
/// primitives (plus the worker's `SendPort` in [WorkerHello]), so messages can
/// be logged and fuzzed. The meaning of `id` depends on the type:
///
/// | Direction | `t` | `id` | Other fields |
/// | --- | --- | --- | --- |
/// | worker → main | `hello` | 0 | `port` |
/// | main → worker | `load` | request id | `bundlePath`, `sha256`, `entryPoints`, `hostMembers`, `apiVersion`, limits, `cancelFlag` |
/// | main → worker | `call` | call id | `entryPoint`, `args` (JSON array) |
/// | worker → main | `host` | host request id (chosen by the shim) | `call`, `member`, `args` (JSON array) |
/// | main → worker | `hostResult` | host request id | `call`, `json` (JSON array of one value) |
/// | main → worker | `hostError` | host request id | `call`, `code`, `message`, `reason`?, `retryAfterSeconds`? |
/// | main → worker | `cancel` | call id | |
/// | worker → main | `log` | call id (0 while loading) | `level`, `message`, `fields`? (JSON object), `dropped` |
/// | worker → main | `working` | call id | `busy` |
/// | worker → main | `result` | request or call id | `json`? |
/// | worker → main | `error` | request or call id | `fatal`, `kind`, `reason`/`code`, `entryPoint`?, `message`, `thrown`? |
/// | main → worker | `dispose` | 0 | |
/// | worker → main | `disposed` | 0 | `freed` |
///
/// The main isolate treats every worker message as untrusted input:
/// [WorkerMessage.fromWire] checks types and bounds and throws
/// [FormatException] for anything else, and `plugin_runtime.dart` checks
/// what the message refers to (a call in flight, a granted member, a fresh
/// host request id).
library;

import 'dart:convert';
import 'dart:isolate';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'runtime_errors.dart';

/// The `t` values.
abstract final class MessageType {
  static const hello = 'hello';
  static const load = 'load';
  static const call = 'call';
  static const dispose = 'dispose';
  static const result = 'result';
  static const error = 'error';
  static const disposed = 'disposed';

  /// Worker asks the main isolate for a host service.
  static const host = 'host';

  /// Main isolate resolves or rejects a pending host promise.
  static const hostResult = 'hostResult';
  static const hostError = 'hostError';

  /// Main isolate cancels a call.
  static const cancel = 'cancel';

  /// The worker starts or stops computing host calls itself.
  static const working = 'working';

  /// A structured log entry from the plugin.
  static const log = 'log';
}

/// A message on the wire.
typedef WireMessage = Map<String, Object?>;

/// Levels of `host.log` (plugin-host-api spec, "Settings and logging
/// services"); the wire name is the member name after `log.`.
enum PluginLogLevel { debug, info, warn, error }

final _memberName = RegExp(r'^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)?$');

/// Whether [name] is a well-formed host member name (`fetch`,
/// `storage.get`).
bool isHostMemberName(String name) =>
    name.length <= maxHostMemberChars && _memberName.hasMatch(name);

/// Limits a worker creates its sandbox with (defaults: `policy.dart`).
final class SandboxLimits {
  const SandboxLimits({
    required this.memoryBytes,
    required this.stackBytes,
    required this.cpuBudget,
  });

  final int memoryBytes;
  final int stackBytes;

  /// CPU budget of the bundle evaluation, and of each call (time awaiting
  /// host services is not charged).
  final Duration cpuBudget;
}

/// Base of all protocol messages.
sealed class WorkerMessage {
  const WorkerMessage(this.id);

  /// Correlation id; see the table in the library comment.
  final int id;

  String get type;

  WireMessage toWire() => {'t': type, 'id': id, ..._fields()};

  WireMessage _fields();

  /// Decodes [wire]; throws [FormatException] for anything unknown,
  /// malformed or out of bounds.
  static WorkerMessage fromWire(Object? wire) {
    if (wire is! Map<String, Object?>) {
      throw const FormatException('not a protocol message');
    }
    final id = wire['id'];
    if (id is! int || id < 0) throw const FormatException('missing id');
    T field<T>(String name) {
      final v = wire[name];
      if (v is! T) throw FormatException('bad field $name');
      return v;
    }

    String text(String name, int max) {
      final v = field<String>(name);
      if (v.length > max) throw FormatException('field $name too long');
      return v;
    }

    String? optionalText(String name, int max) {
      final v = field<String?>(name);
      if (v != null && v.length > max) {
        throw FormatException('field $name too long');
      }
      return v;
    }

    int positive(String name) {
      final v = field<int>(name);
      if (v < 1) throw FormatException('field $name out of range');
      return v;
    }

    return switch (wire['t']) {
      MessageType.hello => WorkerHello(field<SendPort>('port')),
      MessageType.load => LoadRequest(
        id,
        bundlePath: field<String>('bundlePath'),
        expectedSha256: field<String>('sha256'),
        entryPoints: field<List<Object?>>('entryPoints').cast<String>(),
        hostMembers: field<List<Object?>>('hostMembers').cast<String>(),
        hostValues: Map.unmodifiable(
          field<Map<Object?, Object?>>('hostValues').cast<String, String>(),
        ),
        apiVersion: field<String>('apiVersion'),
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
      MessageType.host => HostRequestMessage(
        _hostId(id),
        callId: positive('call'),
        member: _member(text('member', maxHostMemberChars)),
        argsJson: text('args', maxPluginValueBytes),
      ),
      MessageType.hostResult => HostResultMessage(
        _hostId(id),
        callId: positive('call'),
        json: field<String>('json'),
      ),
      MessageType.hostError => HostErrorMessage(
        _hostId(id),
        callId: positive('call'),
        code: field<String>('code'),
        message: field<String>('message'),
        reason: field<String?>('reason'),
        retryAfterSeconds: field<num?>('retryAfterSeconds'),
      ),
      MessageType.cancel => CancelRequest(id),
      MessageType.working => WorkingMessage(id, busy: field<bool>('busy')),
      MessageType.log => LogMessage(
        id,
        level: _level(field<String>('level')),
        message: text('message', maxLogMessageChars),
        fieldsJson: optionalText('fields', maxLogFieldsChars),
        dropped: _count(field<int>('dropped')),
      ),
      MessageType.result => ResultReply(
        id,
        json: optionalText('json', maxPluginValueBytes),
      ),
      MessageType.error => ErrorReply._fromWire(id, wire),
      MessageType.disposed => DisposedReply(id, freed: field<bool>('freed')),
      _ => throw const FormatException('unknown message type'),
    };
  }

  static int _hostId(int id) {
    if (id < 1 || id > 0xFFFFFFFF) {
      throw const FormatException('host request id out of range');
    }
    return id;
  }

  static String _member(String name) {
    if (!isHostMemberName(name)) {
      throw const FormatException('malformed host member');
    }
    return name;
  }

  static PluginLogLevel _level(String name) {
    for (final l in PluginLogLevel.values) {
      if (l.name == name) return l;
    }
    throw const FormatException('unknown log level');
  }

  static int _count(int n) {
    if (n < 0 || n > 0x7FFFFFFF) {
      throw const FormatException('dropped count out of range');
    }
    return n;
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
/// against [expectedSha256], create the sandbox under [limits], install the
/// frozen `host` object (the `log.*` members plus [hostMembers] and
/// [hostValues], with
/// `host.apiVersion` [apiVersion] and `host.PluginError`), evaluate
/// the bundle once and check that every one of [entryPoints] is a function.
/// [cancelFlagAddress] is the native int32 cancel flag the main isolate owns
/// (design D4: native memory shared across isolates); it is freed only
/// after the worker isolate has exited.
final class LoadRequest extends WorkerMessage {
  const LoadRequest(
    super.id, {
    required this.bundlePath,
    required this.expectedSha256,
    required this.entryPoints,
    required this.limits,
    required this.cancelFlagAddress,
    required this.apiVersion,
    this.hostMembers = const [],
    this.hostValues = const {},
  });

  final String bundlePath;
  final String expectedSha256;
  final List<String> entryPoints;

  /// The async host members granted to the plugin (`fetch`,
  /// `storage.get`, ...), in the order the worker defines them.
  final List<String> hostMembers;

  /// The plugin's negotiated API version (`major.minor`), shown to it as
  /// `host.apiVersion`.
  final String apiVersion;

  /// The read-only string members granted to the plugin besides
  /// `apiVersion` (`auth.callbackUrl`), defined after [hostMembers].
  final Map<String, String> hostValues;
  final SandboxLimits limits;
  final int cancelFlagAddress;

  @override
  String get type => MessageType.load;

  @override
  WireMessage _fields() => {
    'bundlePath': bundlePath,
    'sha256': expectedSha256,
    'entryPoints': entryPoints,
    'hostMembers': hostMembers,
    'hostValues': hostValues,
    'apiVersion': apiVersion,
    'memoryBytes': limits.memoryBytes,
    'stackBytes': limits.stackBytes,
    'cpuBudgetUs': limits.cpuBudget.inMicroseconds,
    'cancelFlag': cancelFlagAddress,
  };
}

/// Main to worker: call [entryPoint] with the JSON array [argsJson]. The id
/// is the call id: host requests, log entries, the cancel request and the
/// final reply carry it. Deadlines are kept on the main isolate (task 2.7),
/// which interrupts the call through the cancel flag.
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

/// Worker to main: plugin code called the async host member [member] during
/// call [callId]; the id is the host request id chosen by the shim.
/// [argsJson] is the JSON array of arguments, already passed through the
/// structural serializer and its limits.
final class HostRequestMessage extends WorkerMessage {
  const HostRequestMessage(
    super.id, {
    required this.callId,
    required this.member,
    required this.argsJson,
  });

  final int callId;
  final String member;
  final String argsJson;

  @override
  String get type => MessageType.host;

  @override
  WireMessage _fields() => {'call': callId, 'member': member, 'args': argsJson};
}

/// Main to worker: host request id succeeded; [json] is a JSON array
/// holding exactly the result value.
final class HostResultMessage extends WorkerMessage {
  const HostResultMessage(super.id, {required this.callId, required this.json});

  final int callId;
  final String json;

  @override
  String get type => MessageType.hostResult;

  @override
  WireMessage _fields() => {'call': callId, 'json': json};
}

/// Main to worker: host request id failed; the plugin's promise rejects
/// with an Error carrying these error-taxonomy fields (plugin-host-api
/// spec, "Error taxonomy").
final class HostErrorMessage extends WorkerMessage {
  const HostErrorMessage(
    super.id, {
    required this.callId,
    required this.code,
    required this.message,
    this.reason,
    this.retryAfterSeconds,
  });

  final int callId;
  final String code;
  final String message;
  final String? reason;
  final num? retryAfterSeconds;

  /// The JSON array of one object the shim builds the error from.
  String get errorJson => jsonEncode([
    {
      'code': code,
      'message': message,
      'reason': ?reason,
      if (retryAfterSeconds case final n? when n.isFinite)
        'retryAfterSeconds': n,
    },
  ]);

  @override
  String get type => MessageType.hostError;

  @override
  WireMessage _fields() => {
    'call': callId,
    'code': code,
    'message': message,
    'reason': reason,
    'retryAfterSeconds': retryAfterSeconds,
  };
}

/// Worker to main: during call [id] the worker started ([busy]) or finished
/// computing host calls that never reach the main isolate (`crypto.sha256`).
/// Sent only when that changes, not per host call. The main isolate needs it
/// for one thing: the call's deadline runs meanwhile, also while a sign-in
/// sheet waits for the user.
final class WorkingMessage extends WorkerMessage {
  const WorkingMessage(super.id, {required this.busy});

  final bool busy;

  @override
  String get type => MessageType.working;

  @override
  WireMessage _fields() => {'busy': busy};
}

/// Main to worker: cancel call [id]. The worker drops the call's promise
/// and every outstanding host request without running more plugin code and
/// answers with an [ErrorReply] holding [PluginCallCancelled] (or, if the
/// cancel flag interrupted running code first, the fatal fault).
final class CancelRequest extends WorkerMessage {
  const CancelRequest(super.id);

  @override
  String get type => MessageType.cancel;

  @override
  WireMessage _fields() => const {};
}

/// Worker to main: a `host.log.*` entry of call [id] (0: during the bundle
/// load). [message] is at most [maxLogMessageChars] and [fieldsJson] (a
/// JSON object) at most [maxLogFieldsChars]. When [dropped] is not 0 the
/// entry is instead the host's notice that this many entries of the call
/// were dropped (its message is ignored).
final class LogMessage extends WorkerMessage {
  const LogMessage(
    super.id, {
    required this.level,
    required this.message,
    this.fieldsJson,
    this.dropped = 0,
  });

  final PluginLogLevel level;
  final String message;
  final String? fieldsJson;
  final int dropped;

  @override
  String get type => MessageType.log;

  @override
  WireMessage _fields() => {
    'level': level.name,
    'message': message,
    'fields': fieldsJson,
    'dropped': dropped,
  };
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
    if (fatal is! bool ||
        message is! String ||
        message.length > maxWorkerErrorChars ||
        entryPoint is! String? ||
        (entryPoint != null && entryPoint.length > maxEntryPointNameChars)) {
      throw const FormatException('bad error message');
    }
    final PluginRuntimeException error;
    switch (wire['kind']) {
      case 'fault':
        final reason = PluginFaultReason.fromWireName('${wire['reason']}');
        if (reason == null) throw const FormatException('bad fault reason');
        error = PluginFault(
          reason,
          entryPoint: entryPoint,
          message: message,
          thrown: _thrownFromWire(wire['thrown']),
        );
      case 'damaged':
        final code = PackageErrorCode.fromCode('${wire['code']}');
        if (code == null) throw const FormatException('bad package code');
        error = PluginDamaged(PackageError(code, detail: message));
      case 'cancelled':
        error = const PluginCallCancelled();
      default:
        throw const FormatException('bad error kind');
    }
    return ErrorReply(id, error, fatal: fatal);
  }

  /// A [PluginFault], [PluginDamaged] or [PluginCallCancelled].
  final PluginRuntimeException error;
  final bool fatal;

  @override
  String get type => MessageType.error;

  @override
  WireMessage _fields() => {
    'fatal': fatal,
    ...switch (error) {
      PluginFault(
        :final reason,
        :final entryPoint,
        :final message,
        :final thrown,
      ) =>
        {
          'kind': 'fault',
          'reason': reason.wireName,
          'entryPoint': entryPoint,
          'message': message,
          'thrown': thrown == null
              ? null
              : {
                  'name': thrown.name,
                  'message': thrown.message,
                  'code': thrown.code,
                  'reason': thrown.reason,
                  'retryAfterSeconds': thrown.retryAfterSeconds,
                  'origin': thrown.origin?.wireName,
                  'preparing': thrown.preparing,
                },
        },
      PluginDamaged(error: final e) => {
        'kind': 'damaged',
        'code': e.codeName,
        'entryPoint': null,
        'message': e.detail,
      },
      PluginCallCancelled() => {
        'kind': 'cancelled',
        'entryPoint': null,
        'message': '',
      },
      _ => throw ArgumentError.value(error, 'error', 'not sent by a worker'),
    },
  };
}

PluginThrown? _thrownFromWire(Object? wire) {
  if (wire == null) return null;
  if (wire is! Map<String, Object?>) {
    throw const FormatException('bad thrown value');
  }
  final name = wire['name'];
  final message = wire['message'];
  final code = wire['code'];
  final reason = wire['reason'];
  final retry = wire['retryAfterSeconds'];
  final originName = wire['origin'];
  final preparingWire = wire['preparing'];
  final preparing = preparingWire is Map<String, Object?>
      ? preparingFromRecord(preparingWire)
      : null;
  final origin = PluginErrorOrigin.fromWireName(
    originName is String ? originName : null,
  );
  if (name is! String ||
      name.length > maxPluginErrorNameChars ||
      message is! String ||
      message.length > maxWorkerErrorChars ||
      code is! String? ||
      (code != null && code.length > maxPluginErrorCodeChars) ||
      reason is! String? ||
      (reason != null && reason.length > maxPluginErrorCodeChars) ||
      retry is! num? ||
      (retry != null && !retry.isFinite) ||
      (originName != null && origin == null)) {
    throw const FormatException('bad thrown value');
  }
  return PluginThrown(
    name: name,
    message: message,
    code: code,
    reason: reason,
    retryAfterSeconds: retry,
    origin: origin,
    preparing: preparing,
  );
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
