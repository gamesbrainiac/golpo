/// What the app sees of a plugin call (task 4.4 of add-plugin-runtime;
/// plugin-host-api spec, "Error taxonomy"): a value, or a typed failure.
/// Expected failures are never thrown.
library;

import 'package:golpo_core/golpo_core.dart' show PreparingDetail;

import '../runtime/runtime_errors.dart';

/// Why a gateway call produced no value.
///
/// The first five are the error taxonomy of the plugin-host-api spec, in its
/// wire spelling ([wireName]); the rest are outcomes the host decides itself.
enum GatewayErrorCode {
  /// The plugin's account needs signing in (`auth-required`).
  authRequired('auth-required'),

  /// The user does not own the title, or it is gone (`not-entitled`; reason
  /// `not-found` for an unknown id).
  notEntitled('not-entitled'),

  /// The plugin's store, or the host's call queue, asked the caller to wait
  /// (`rate-limited`); see [GatewayError.retryAfterSeconds].
  rateLimited('rate-limited'),

  /// The plugin could not reach its service (`network`).
  network('network'),

  /// The plugin broke the contract or the sandbox limits (`plugin-fault`);
  /// [GatewayError.reason] says how. Counts toward suspension.
  pluginFault('plugin-fault'),

  /// The plugin does not declare the capability of the entry point, so the
  /// plugin was not called (spec, "Entry points are gated by capability").
  unsupported('unsupported'),

  /// The user disabled the plugin; it was not called.
  disabled('disabled'),

  /// The plugin is suspended (paused after repeated faults, or after an
  /// unexplained credit drop); it was not called.
  suspended('suspended'),

  /// No such plugin is installed (or it was removed during the call).
  notInstalled('not-installed'),

  /// The caller cancelled through its `CallCancellation`.
  cancelled('cancelled'),

  /// An argument the app passed was refused before anything was sent; the
  /// plugin was not called. A programming error of the caller.
  invalidArgument('invalid-argument'),

  /// The stored bundle failed its integrity check; reinstalling is the
  /// remedy.
  damaged('damaged'),

  /// The plugin was updated or the runtime shut down while the call waited;
  /// retrying is safe.
  unavailable('unavailable'),

  /// `acquire` was refused because its `SpendConfirmation` does not cover
  /// it: [GatewayError.reason] is the `SpendRefusal` (`spent`, `expired`,
  /// `other-plugin`, `other-book`). The plugin was not called; the app asks
  /// the user again.
  confirmationRefused('confirmation-refused');

  const GatewayErrorCode(this.wireName);

  final String wireName;

  /// Whether this is one of the five taxonomy codes of the spec.
  bool get isTaxonomy => index <= pluginFault.index;
}

/// A failed gateway call. Every field is host-made except [message].
final class GatewayError {
  const GatewayError({
    required this.code,
    required this.pluginId,
    this.entryPoint,
    this.reason,
    this.retryAfterSeconds,
    this.message,
    this.pluginSuspended = false,
    this.suspensionReason,
    this.preparing,
    this.delivered = false,
  });

  final GatewayErrorCode code;

  final String pluginId;

  /// The entry point (`search`, ...) that was called or refused.
  final String? entryPoint;

  /// The taxonomy `reason`: the plugin's (`not-found`, `cancelled`) or the
  /// host's (`offline`) for a reported error; the `plugin-fault` reason
  /// (`invalid-output`, `timeout`, ...); `capability-missing` for
  /// [GatewayErrorCode.unsupported]; `queue-full`, `queue-wait` or
  /// `slot-needed` for a host refusal; the argument's name for
  /// [GatewayErrorCode.invalidArgument].
  final String? reason;

  /// For [GatewayErrorCode.rateLimited]: seconds to wait before calling the
  /// same entry point again; null means the caller's default back-off. Also
  /// set on the `balance-unavailable` refusal of an `acquire` whose balance
  /// read was rate limited (the spend was not made), so the screen can say
  /// how long to wait.
  final int? retryAfterSeconds;

  /// The plugin's own message of a reported error: plain text of at most 200
  /// characters, plugin-controlled, to be shown attributed to the plugin and
  /// never as markup. The plugin's registered secrets and credentials the
  /// log pattern rules recognise are replaced by `[redacted]` (redacted
  /// before the text was cut). Null for every failure the host decided.
  final String? message;

  /// Whether the plugin is suspended now (also true when this very failure
  /// was the fault that suspended it).
  final bool pluginSuspended;

  /// Why, when [pluginSuspended].
  final SuspensionReason? suspensionReason;

  /// What the host kept of the plugin's `preparing` detail (host API 1.2,
  /// add-librivox-debrid design D15; `keepPreparingDetail`). Set only on a
  /// `getDownload` failure with code [GatewayErrorCode.rateLimited] and a
  /// [retryAfterSeconds] from a plugin declaring API 1.2 or later; null
  /// otherwise, and when nothing passed. Never in [toString] or a log.
  final PreparingDetail? preparing;

  /// The plugin already had the call when the host stopped it, because the
  /// plugin was removed, turned off or paused: what it did is not known, so
  /// an `acquire` may have spent. False for a call the plugin never got, and
  /// for every other failure, whose [code] says what is known.
  final bool delivered;

  /// This error with [preparing] set to [detail].
  GatewayError withPreparing(PreparingDetail? detail) => GatewayError(
    code: code,
    pluginId: pluginId,
    entryPoint: entryPoint,
    reason: reason,
    retryAfterSeconds: retryAfterSeconds,
    message: message,
    pluginSuspended: pluginSuspended,
    suspensionReason: suspensionReason,
    preparing: detail,
    delivered: delivered,
  );

  @override
  String toString() =>
      'GatewayError(${code.wireName}'
      '${reason == null ? '' : '/$reason'}, $pluginId'
      '${entryPoint == null ? '' : '.$entryPoint'}'
      '${retryAfterSeconds == null ? '' : ', retry after ${retryAfterSeconds}s'}'
      '${pluginSuspended ? ', suspended' : ''})';
}

/// The outcome of a gateway call: [GatewaySuccess] or [GatewayFailure].
sealed class GatewayResult<T> {
  const GatewayResult();

  bool get isSuccess => this is GatewaySuccess<T>;

  /// The value, or null on failure.
  T? get valueOrNull => switch (this) {
    GatewaySuccess<T>(:final value) => value,
    GatewayFailure<T>() => null,
  };

  /// The error, or null on success.
  GatewayError? get errorOrNull => switch (this) {
    GatewaySuccess<T>() => null,
    GatewayFailure<T>(:final error) => error,
  };
}

/// The plugin answered and the answer passed its contract.
final class GatewaySuccess<T> extends GatewayResult<T> {
  const GatewaySuccess(this.value, {this.issueCount = 0});

  final T value;

  /// How many items or fields the host dropped or cut from the answer (they
  /// were logged to the plugin log); 0 for a clean answer.
  final int issueCount;

  @override
  String toString() => 'GatewaySuccess($issueCount issues)';
}

/// The call did not produce a value.
final class GatewayFailure<T> extends GatewayResult<T> {
  const GatewayFailure(this.error);

  final GatewayError error;

  GatewayErrorCode get code => error.code;

  @override
  String toString() => 'GatewayFailure($error)';
}
