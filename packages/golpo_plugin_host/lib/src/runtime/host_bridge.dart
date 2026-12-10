/// The main-isolate seams of the plugin bridge (design D3): how host
/// requests from plugin code reach host services ([HostDispatcher], real
/// services in group 3), where plugin log entries go ([PluginLogSink]: the
/// log store of task 2.10, behind the redaction of task 2.11), and what the
/// watchdog of task 2.7 can observe about a call ([PluginCallObserver]).
library;

import 'dart:async';

import 'watchdog.dart';
import 'worker_protocol.dart';

export 'worker_protocol.dart' show PluginLogLevel;

/// One host request from plugin code: `host.<member>(...args)` called during
/// call [callId] of plugin [pluginId].
///
/// [pluginId] is the verified manifest id the runtime was created with,
/// never a value from plugin code (design D6). [args] is plain JSON data
/// that already passed the shim's structural serializer and its limits; it
/// is still plugin-controlled and services validate it.
final class HostRequest {
  HostRequest({
    required this.pluginId,
    required this.callId,
    required this.entryPoint,
    required this.requestId,
    required this.member,
    required this.args,
    required this.cancellation,
  });

  final String pluginId;
  final int callId;
  final String entryPoint;

  /// Unique per runtime (chosen by the shim).
  final int requestId;

  /// A member the runtime granted, such as `fetch` or `storage.get`.
  final String member;

  /// The arguments (unmodifiable).
  final List<Object?> args;

  /// Fires when the result is no longer wanted: the call was cancelled,
  /// timed out, ended without awaiting it, or the runtime went away. A
  /// service should stop its work then (abort a fetch); whatever it
  /// returns afterwards is discarded.
  final HostCallCancellation cancellation;
}

/// Cancellation signal of one [HostRequest].
final class HostCallCancellation {
  HostCallCancellation();

  final _done = Completer<void>();

  /// Whether the result is no longer wanted.
  bool get isCancelled => _done.isCompleted;

  /// Completes when the result is no longer wanted (never fails).
  Future<void> get whenCancelled => _done.future;

  /// Called by the runtime; idempotent.
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// A host service's refusal, delivered to plugin code as a rejected
/// promise whose value is an Error with these fields (plugin-host-api spec,
/// "Error taxonomy": `code` is `auth-required`, `not-entitled`,
/// `rate-limited`, `network` or `plugin-fault`; for example `network`
/// reason `domain-not-allowed`). Any other exception a service throws
/// reaches the plugin as `plugin-fault` reason `host-error` with a generic
/// message, so host internals never leak into plugin code.
final class HostCallError implements Exception {
  const HostCallError(
    this.code,
    this.message, {
    this.reason,
    this.retryAfterSeconds,
  });

  final String code;
  final String message;
  final String? reason;
  final num? retryAfterSeconds;

  @override
  String toString() =>
      'HostCallError($code${reason == null ? '' : '/$reason'}: $message)';
}

/// Performs host requests for one plugin runtime. Group 3 supplies the real
/// services (fetch, storage, secure storage, settings, sign-in).
abstract interface class HostDispatcher {
  /// Performs [request]. Completes with a JSON-encodable value (the
  /// plugin's promise resolves with a pristine copy of it, built in the
  /// sandbox by the shim's strict JSON reader under the output limits), or
  /// fails with a [HostCallError]. The returned future may outlive the
  /// request: see [HostRequest.cancellation].
  Future<Object?> dispatch(HostRequest request);
}

/// One plugin log entry (plugin-sandbox spec, "Per-plugin structured
/// logs"). Not yet redacted: the sink (task 2.11) redacts before storing.
final class PluginLogEntry {
  const PluginLogEntry({
    required this.pluginId,
    required this.time,
    required this.level,
    required this.message,
    this.fields,
    this.callId,
    this.entryPoint,
    this.fromHost = false,
  });

  final String pluginId;

  /// When the main isolate received it.
  final DateTime time;
  final PluginLogLevel level;

  /// At most `maxLogMessageChars`; plugin-controlled unless [fromHost].
  final String message;

  /// The second argument of `host.log.*` when it was a JSON object.
  final Map<String, Object?>? fields;

  /// The call, or null for an entry written while the bundle loaded.
  final int? callId;
  final String? entryPoint;

  /// True for the host's own notices (for example how many entries a
  /// call dropped).
  final bool fromHost;
}

/// Receives plugin log entries (task 2.10 stores them, task 2.11 redacts
/// them first). Called on the main isolate; must not throw (an exception is
/// reported to the zone and the entry is lost).
abstract interface class PluginLogSink {
  void add(PluginLogEntry entry);
}

/// Observes the calls of one runtime. The watchdog (task 2.7, inside
/// `PluginRuntime`) owns wall-clock deadlines; CPU time is charged by the
/// shim only while plugin code runs, so host waits never count against the
/// CPU budget; these events say when a call is waiting for the host and
/// report every fault. Methods are called on the main isolate and must not
/// throw.
abstract class PluginCallObserver {
  const PluginCallObserver();

  /// Call [callId] of [entryPoint] was sent to the worker.
  void callStarted(int callId, String entryPoint) {}

  /// Host request [requestId] of call [callId] was dispatched.
  void hostWaitStarted(int callId, int requestId, String member) {}

  /// Host request [requestId] was answered, aborted or discarded.
  void hostWaitEnded(int callId, int requestId) {}

  /// Call [callId] completed (with a value or an error).
  void callEnded(int callId) {}

  /// A load or call ended with a `plugin-fault` (task 2.8 counts these to
  /// suspend a plugin; the log records them). Called before the caller's
  /// future completes with [PluginFaultEvent.fault].
  void faulted(PluginFaultEvent event) {}
}
