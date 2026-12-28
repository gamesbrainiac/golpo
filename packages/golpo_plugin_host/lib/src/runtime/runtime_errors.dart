/// Typed failures of a plugin runtime (plugin-sandbox spec; error taxonomy
/// of the plugin-host-api spec, "Plugin errors").
library;

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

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

  /// The host refused a download descriptor (contract validation, spec
  /// "Download descriptor contract"): an off-allowlist URL, a bad size and so
  /// on.
  invalidDescriptor('invalid-descriptor'),

  /// A content key named a cipher the host does not implement (spec
  /// "Content-key descriptors").
  unsupportedCipher('unsupported-cipher'),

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
/// (it may contain plugin-controlled text). A fault that leaves a runtime
/// (thrown, reported to observers, `lastFailure`) has [message] and every
/// text of [thrown] redacted of the plugin's registered secrets and of
/// credentials the log pattern rules recognise (`redactPluginFault`).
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
  /// with. Its fields are plugin-controlled and unvalidated; the runtime
  /// passes every such fault through `normalizePluginFailure` (task 3.2),
  /// which turns a genuine `host.PluginError` with a non-fault code into a
  /// [PluginReportedError] and leaves everything else a `plugin-fault`.
  final PluginThrown? thrown;

  /// The host-api error code.
  String get code => 'plugin-fault';

  @override
  String toString() =>
      'PluginFault(${reason.wireName}'
      '${entryPoint == null ? '' : ', $entryPoint'}'
      '${message.isEmpty ? '' : ': $message'})';
}

/// Who created a thrown `host.PluginError`.
enum PluginErrorOrigin {
  /// Plugin code called `host.PluginError(...)`.
  plugin('plugin'),

  /// The host created it: a rejected host call (for example `network`
  /// reason `offline` from `host.fetch`) or a refusal by the shim, which
  /// the plugin rethrew.
  host('host');

  const PluginErrorOrigin(this.wireName);

  final String wireName;

  static PluginErrorOrigin? fromWireName(String? name) {
    for (final o in values) {
      if (o.wireName == name) return o;
    }
    return null;
  }
}

/// Longest `preparing.provider` the shim records (UTF-8 bytes, so also
/// UTF-16 code units): `PREPARING_PROVIDER_CAP` of native/golpo_qjs.c.
// not-a-limit: the shape bound of the shim's record; the host's limit is maxPreparingProviderChars.
const preparingRecordProviderCap = 160;

/// Longest `preparing.stage` the shim records: `THROWN_FIELD_CAP`, the cap
/// of a code or reason.
const preparingRecordStageCap = maxPluginErrorCodeChars;

/// The `preparing` object of a shim record (or of a worker message) reduced
/// to what the shim may carry: `provider` and `stage` strings within their
/// caps and a finite `progress`; every other key or type is left out. Still
/// untrusted: this bounds the shape, the gateway applies the rules.
Map<String, Object?> preparingFromRecord(Map<String, Object?> record) => {
  if (record['provider'] case final String p
      when p.length <= preparingRecordProviderCap)
    'provider': p,
  if (record['progress'] case final num n when n.isFinite) 'progress': n,
  if (record['stage'] case final String s
      when s.length <= preparingRecordStageCap)
    'stage': s,
};

/// The value a plugin threw, or rejected its entry point's promise with,
/// read by the shim without running plugin code. Every field is
/// plugin-controlled text, bounded by the shim (name 128 bytes, message 4096
/// bytes, code and reason at most 64 bytes each).
final class PluginThrown {
  const PluginThrown({
    this.name = '',
    this.message = '',
    this.code,
    this.reason,
    this.retryAfterSeconds,
    this.origin,
    this.preparing,
  });

  /// The Error's `name` ('' for a thrown non-Error value; "PluginError" for
  /// a `host.PluginError`).
  final String name;

  /// The Error's `message`, or the string form of a thrown primitive.
  final String message;

  /// The `code`, `reason` and `retryAfterSeconds` of a thrown
  /// `host.PluginError`, from the record the shim fixed when the instance
  /// was made (never from properties). Null for anything else, including
  /// an Error that merely has a `code` property.
  final String? code;
  final String? reason;
  final num? retryAfterSeconds;

  /// Who created the thrown `host.PluginError`, or null when the thrown
  /// value is not one (the shim's class brand decides, not its shape).
  final PluginErrorOrigin? origin;

  /// The `preparing` option of a plugin-made `host.PluginError` (host API
  /// 1.2, add-librivox-debrid design D15), from the shim's record: at most
  /// the keys `provider` and `stage` (strings) and `progress` (a finite
  /// number). Untrusted plugin output: only the gateway's
  /// `keepPreparingDetail` may turn it into something shown. Null when the
  /// plugin gave no such option. Never logged, never in [toString].
  final Map<String, Object?>? preparing;

  /// Whether the thrown value is a genuine `host.PluginError`.
  bool get isPluginError => origin != null;

  @override
  String toString() =>
      'PluginThrown($name: $message'
      '${code == null ? '' : ', code: $code'}'
      '${reason == null ? '' : ', reason: $reason'}'
      '${origin == null ? '' : ', origin: ${origin!.wireName}'})';
}

/// A failure a plugin reported deliberately by throwing (or rejecting
/// with) a `host.PluginError` whose code is one of the non-fault codes of
/// the error taxonomy (plugin-host-api spec, "Error taxonomy"). Not a
/// plugin fault: it is never reported to `PluginCallObserver.faulted` and
/// never counts toward suspension. Built only by `normalizePluginFailure`,
/// which validates and bounds every field.
sealed class PluginReportedError extends PluginRuntimeException {
  const PluginReportedError({
    required this.message,
    required this.origin,
    this.reason,
    this.entryPoint,
  });

  /// The plugin's message as plain text: at most 200 characters, control
  /// and bidirectional-override characters replaced by spaces, registered
  /// secrets and recognised credentials redacted before the cut. Still
  /// plugin-controlled: show it as text, attributed to the plugin.
  final String message;

  /// For a plugin-made error, a reason of the spec's plugin vocabulary for
  /// [code] (`not-found` for `not-entitled`, `cancelled` for
  /// `auth-required`); for a host-made error the plugin rethrew, the
  /// host's reason (such as `offline`). Null otherwise.
  final String? reason;

  /// Who created the error (a plugin may rethrow a host call's rejection).
  final PluginErrorOrigin origin;

  /// The entry point that failed.
  final String? entryPoint;

  /// The host-api error code.
  String get code;

  @override
  String toString() =>
      '$runtimeType($code${reason == null ? '' : '/$reason'}'
      '${entryPoint == null ? '' : ', $entryPoint'}, ${origin.wireName}: '
      '$message)';
}

/// `auth-required`: the plugin's account needs signing in again.
final class PluginAuthRequired extends PluginReportedError {
  const PluginAuthRequired({
    required super.message,
    required super.origin,
    super.reason,
    super.entryPoint,
  });

  @override
  String get code => 'auth-required';
}

/// `not-entitled`: the user does not own the title (or it is not found).
final class PluginNotEntitled extends PluginReportedError {
  const PluginNotEntitled({
    required super.message,
    required super.origin,
    super.reason,
    super.entryPoint,
  });

  @override
  String get code => 'not-entitled';
}

/// `rate-limited`, reported by the plugin (its store refused): the caller
/// should not call the same entry point again for [retryAfterSeconds]
/// (null: the caller's default back-off). Unlike [PluginRateLimited] (the
/// scheduler's own refusal), the plugin was called.
final class PluginReportedRateLimit extends PluginReportedError {
  const PluginReportedRateLimit({
    required super.message,
    required super.origin,
    super.reason,
    super.entryPoint,
    this.retryAfterSeconds,
    this.preparing,
  });

  /// A whole number of seconds in 0..`maxPluginRetryAfterSeconds`, or null.
  final int? retryAfterSeconds;

  /// The raw, unvalidated `preparing` option of the error
  /// ([PluginThrown.preparing]); the gateway validates it for `getDownload`
  /// only. Never logged.
  final Map<String, Object?>? preparing;

  @override
  String get code => 'rate-limited';
}

/// `network`: the plugin could not reach its service.
final class PluginNetworkError extends PluginReportedError {
  const PluginNetworkError({
    required super.message,
    required super.origin,
    super.reason,
    super.entryPoint,
  });

  @override
  String get code => 'network';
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

/// Why a [PluginRateLimited] refusal happened.
enum RateLimitReason {
  /// The plugin already had a call running and `pluginMaxQueuedCalls`
  /// waiting (plugin-sandbox spec, "Concurrency per plugin").
  queueFull('queue-full'),

  /// The call waited `pluginQueueWaitLimit` behind other calls of the same
  /// plugin without starting.
  queueWait('queue-wait'),

  /// The call was running and was stopped, because every loaded runtime was
  /// busy and another plugin had waited `pluginPlacePatience` for one. The
  /// one reason of a call the plugin has seen; never given to a spend, a
  /// sign-in or a sign-out.
  slotNeeded('slot-needed');

  const RateLimitReason(this.wireName);

  final String wireName;
}

/// The call was bound to a plugin generation (`PluginScheduler.call`) that is
/// over: the plugin was updated, or its account changed. It was not delivered.
final class PluginGenerationChanged extends PluginRuntimeException {
  const PluginGenerationChanged(this.pluginId, this.cause);

  final String pluginId;
  final PluginGenerationCause cause;

  @override
  String toString() => 'PluginGenerationChanged($pluginId, ${cause.name})';
}

/// The host refused a call to a busy plugin without delivering it, or stopped
/// it to make room ([RateLimitReason.slotNeeded]): the spec's `rate-limited`
/// code, raised by the scheduler (task 2.8), never by plugin code. Not a
/// plugin fault: it does not count toward suspension.
final class PluginRateLimited extends PluginRuntimeException {
  const PluginRateLimited(this.reason, {required this.retryAfterSeconds});

  final RateLimitReason reason;

  /// When retrying may succeed, as the error taxonomy's
  /// `retryAfterSeconds` (plugin-host-api spec, "Error taxonomy").
  final int retryAfterSeconds;

  /// The host-api error code.
  String get code => 'rate-limited';

  @override
  String toString() =>
      'PluginRateLimited(${reason.wireName}, retry after '
      '${retryAfterSeconds}s)';
}

/// Why a plugin was taken out of service.
enum SuspensionReason {
  /// It faulted `pluginFaultSuspendThreshold` times within
  /// `pluginFaultWindow` (plugin-sandbox spec, "Crash containment"): lasts
  /// until the user re-enables it or the app restarts, so it is never
  /// persisted.
  repeatedFaults('repeated-faults', survivesRestart: false),

  /// Its store balance dropped without a confirmed acquisition (design D16;
  /// plugin-host-api spec, credit balance monitoring): lasts until the user
  /// re-enables it, across restarts.
  unexplainedCreditDrop('unexplained-credit-drop', survivesRestart: true);

  const SuspensionReason(this.wireName, {required this.survivesRestart});

  final String wireName;

  /// Whether the suspension is written to the `SuspensionStore` and applies
  /// again after an app restart.
  final bool survivesRestart;
}

/// The plugin is suspended: the call was not delivered, or was stopped when
/// the suspension began. The plugin list shows it as paused ("Paused after
/// repeated errors" for [SuspensionReason.repeatedFaults]).
final class PluginSuspended extends PluginRuntimeException {
  const PluginSuspended(this.reason, {this.delivered = false});

  final SuspensionReason reason;

  /// The plugin had the call already: what it did with it is not known.
  final bool delivered;

  /// The management status (plugin-management spec, "Plugin list screen").
  String get status => 'paused';

  @override
  String toString() => 'PluginSuspended(${reason.wireName})';
}

/// No plugin with this id is installed, or it was removed before the call
/// finished (the call was stopped and nothing of it is delivered).
final class PluginNotInstalled extends PluginRuntimeException {
  const PluginNotInstalled(this.pluginId, {this.delivered = false});

  final String pluginId;

  /// The plugin had the call already: what it did with it is not known.
  final bool delivered;

  @override
  String toString() => 'PluginNotInstalled($pluginId)';
}

/// The plugin was updated while the call waited in its queue: the call was
/// delivered to neither version and may be retried.
final class PluginReplaced extends PluginRuntimeException {
  const PluginReplaced(this.pluginId);

  final String pluginId;

  @override
  String toString() => 'PluginReplaced($pluginId)';
}
