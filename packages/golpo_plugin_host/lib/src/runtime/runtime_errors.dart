/// Typed failures of a plugin runtime (plugin-sandbox spec; error taxonomy
/// of the plugin-host-api spec, "Plugin errors").
library;

import 'package:golpo_core/golpo_core.dart';

import 'runtime_state.dart';

/// The `reason` of a `plugin-fault`. [wireName] is the stable string the
/// specs use.
enum PluginFaultReason {
  /// The CPU budget was spent (also by top-level code at load).
  cpuLimit('cpu-limit'),

  /// The wall-clock deadline passed (raised by the watchdog, task 2.7), or
  /// the call's promise can never settle: no job is pending and no host
  /// request is outstanding (detected at once by the bridge, task 2.6,
  /// instead of waiting for the deadline).
  timeout('timeout'),

  /// The heap or stack limit was reached.
  memoryLimit('memory-limit'),

  /// A value exceeded the size, depth or item limits.
  outputLimit('output-limit'),

  /// A value was not plain JSON data (getter, function, cycle, ...).
  invalidOutput('invalid-output'),

  /// Plugin code threw (including a syntax error in the bundle).
  exception('exception'),

  /// A capability's required entry point is absent or not a function.
  missingEntryPoint('missing-entry-point'),

  /// The worker isolate died or the engine reported an unexpected state.
  /// Not named by the spec, which reports any host-detected violation as
  /// `plugin-fault`; this reason tells it apart in logs.
  runtimeError('runtime-error');

  const PluginFaultReason(this.wireName);

  final String wireName;

  static PluginFaultReason? fromWireName(String name) {
    for (final r in values) {
      if (r.wireName == name) return r;
    }
    return null;
  }
}

/// Base of every typed error a [PluginRuntime] call completes with. Callers
/// never wait forever: every pending operation ends in a value or one of
/// these.
sealed class PluginRuntimeException implements Exception {
  const PluginRuntimeException();
}

/// A `plugin-fault` with its reason. [entryPoint] names the entry point for
/// [PluginFaultReason.missingEntryPoint] and the called one for call
/// faults. [message] is diagnostic text for logs, never shown to users as is
/// (it may contain plugin-controlled text).
final class PluginFault extends PluginRuntimeException {
  const PluginFault(
    this.reason, {
    this.entryPoint,
    this.message = '',
    this.thrown,
  });

  final PluginFaultReason reason;
  final String? entryPoint;
  final String message;

  /// For [PluginFaultReason.exception]: what the plugin threw or rejected
  /// with. Its fields are plugin-controlled and unvalidated; the error
  /// taxonomy (task 3.2) maps them to `auth-required`, `not-entitled`,
  /// `rate-limited`, `network` or keeps `plugin-fault`.
  final PluginThrown? thrown;

  /// The host-api error code.
  String get code => 'plugin-fault';

  @override
  String toString() =>
      'PluginFault(${reason.wireName}'
      '${entryPoint == null ? '' : ', $entryPoint'}'
      '${message.isEmpty ? '' : ': $message'})';
}

/// The value a plugin threw, or rejected its entry point's promise with,
/// read by the shim without running plugin code. Every field is
/// plugin-controlled text, bounded by the shim (name 128 bytes, message 4096
/// bytes, code and reason within a 1 KB record).
final class PluginThrown {
  const PluginThrown({
    this.name = '',
    this.message = '',
    this.code,
    this.reason,
    this.retryAfterSeconds,
  });

  /// The Error's `name` ('' for a thrown non-Error value).
  final String name;

  /// The Error's `message`, or the string form of a thrown primitive.
  final String message;

  /// Own `code`, `reason` and `retryAfterSeconds` data properties of a
  /// thrown Error (as `host.PluginError` will set them, task 3.2).
  final String? code;
  final String? reason;
  final num? retryAfterSeconds;

  @override
  String toString() =>
      'PluginThrown($name: $message'
      '${code == null ? '' : ', code: $code'}'
      '${reason == null ? '' : ', reason: $reason'})';
}

/// The call was cancelled by the host (plugin-sandbox spec, "Cancellation")
/// before it delivered a result: interpreter execution for it stopped, its
/// pending host operations were aborted, and any late result is discarded.
final class PluginCallCancelled extends PluginRuntimeException {
  const PluginCallCancelled();

  @override
  String toString() => 'PluginCallCancelled';
}

/// The stored bundle is not the one verified at install (hash mismatch) or
/// cannot be read: the plugin is `damaged` and reinstall is offered
/// (plugin-package spec, "Bundle tampered on device after install"). No
/// runtime was created and no byte of the bundle was evaluated.
final class PluginDamaged extends PluginRuntimeException {
  const PluginDamaged(this.error);

  /// `package.hash-mismatch`, or `package.unreadable` / `package.too-large`
  /// when the stored file cannot be read within the package limit.
  final PackageError error;

  /// The management status this failure sets (plugin-management spec).
  String get status => 'damaged';

  /// Reinstalling is the remedy for every damaged plugin.
  bool get offersReinstall => true;

  @override
  String toString() => 'PluginDamaged(${error.codeName})';
}

/// The requested operation is not allowed in the runtime's current state.
final class IllegalTransition extends PluginRuntimeException {
  const IllegalTransition(this.from, this.operation);

  final PluginRuntimeState from;
  final String operation;

  @override
  String toString() =>
      'IllegalTransition: cannot $operation while ${from.name}';
}

/// The runtime was disposed while the operation was pending or before it
/// started.
final class PluginRuntimeDisposed extends PluginRuntimeException {
  const PluginRuntimeDisposed();

  @override
  String toString() => 'PluginRuntimeDisposed';
}
