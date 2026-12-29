/// The plugin host's side of the acquire step (task 2.6 of
/// add-search-and-downloads, SRD-206): the core `AcquirePort` and
/// `EntitlementPort` over [PluginGateway.acquire] and
/// [PluginGateway.getDownload], and the audit redactor.
///
/// How a spend is approved and checked in ONE place (design D6): the core
/// `AcquisitionController` shows the host sheet, makes the `SpendApproval`
/// on Confirm, and redeems it for exactly one call (plugin, source id, cost,
/// 60 seconds, single use). This adapter accepts only the resulting
/// `ApprovalRedeemed` (it cannot be made outside the controller), mints the
/// runtime's `SpendConfirmation` from it with
/// [SpendConfirmationIssuer.issueForRedeemedApproval] (same token, binding
/// and expiry; refused if the approval was presented before), and hands it
/// to the gateway, which checks it again (other plugin, other title,
/// expired, token already redeemed) before the plugin sees anything. The
/// plugin receives the token only as the `confirmationToken` of `acquire`.
library;

import 'package:golpo_core/golpo_core.dart';

import '../logging/redaction.dart';
import '../logging/secret_registry.dart';
import '../runtime/plugin_scheduler.dart';
import 'gateway_result.dart';
import 'plugin_gateway.dart';
import 'spend_confirmation.dart';

/// The ONE table from an `acquire` gateway failure to what the core may
/// conclude. The switch has no default, so a new [GatewayErrorCode] fails
/// to compile here.
///
/// - Clean refusals from the plugin (`not-entitled`, `auth-required`, the
///   plugin's own `rate-limited`): [AcquireRejected], with the plugin's
///   redacted message.
/// - Refused before anything was sent (the confirmation refused, a host
///   gate: unsupported, disabled, suspended, not installed, damaged, an
///   invalid argument or method, the call queue full, the balance read
///   before the spend failed): [AcquireNotSent].
/// - Stopped by the host while the plugin had the call (removed, turned off
///   or paused; [GatewayError.delivered]): [AcquireNoAnswer].
/// - Everything else happened after the call may have left (network,
///   plugin faults including the deadline, cancelled, unavailable):
///   [AcquireNoAnswer]. When unsure, the host assumes the spend may have
///   happened.
AcquireAnswer acquireAnswerForGatewayError(
  GatewayError error, {
  String Function(String text)? redact,
}) {
  if (error.delivered) {
    return AcquireNoAnswer(error.code.wireName, reason: error.reason);
  }
  final message = error.message;
  final shown = message == null || redact == null ? message : redact(message);
  return switch (error.code) {
    GatewayErrorCode.notEntitled ||
    GatewayErrorCode.authRequired => AcquireRejected(
      error.code.wireName,
      reason: error.reason,
      message: shown,
    ),
    GatewayErrorCode.rateLimited => switch (error.reason) {
      'queue-full' ||
      'queue-wait' => AcquireNotSent(error.code.wireName, reason: error.reason),
      // The scheduler never stops a spend; if it did, the plugin had seen it.
      'slot-needed' => AcquireNoAnswer(
        error.code.wireName,
        reason: error.reason,
      ),
      _ => AcquireRejected(
        error.code.wireName,
        reason: error.reason,
        message: shown,
        retryAfterSeconds: error.retryAfterSeconds,
      ),
    },
    GatewayErrorCode.pluginFault => switch (error.reason) {
      'invalid-method' => AcquireNotSent(
        error.code.wireName,
        reason: error.reason,
      ),
      _ => AcquireNoAnswer(error.code.wireName, reason: error.reason),
    },
    GatewayErrorCode.unavailable => switch (error.reason) {
      'balance-unavailable' => AcquireNotSent(
        error.code.wireName,
        reason: error.reason,
        retryAfterSeconds: error.retryAfterSeconds,
      ),
      _ => AcquireNoAnswer(error.code.wireName, reason: error.reason),
    },
    GatewayErrorCode.network || GatewayErrorCode.cancelled => AcquireNoAnswer(
      error.code.wireName,
      reason: error.reason,
    ),
    GatewayErrorCode.unsupported ||
    GatewayErrorCode.disabled ||
    GatewayErrorCode.suspended ||
    GatewayErrorCode.notInstalled ||
    GatewayErrorCode.invalidArgument ||
    GatewayErrorCode.damaged ||
    GatewayErrorCode.confirmationRefused => AcquireNotSent(
      error.code.wireName,
      reason: error.reason,
    ),
  };
}

/// Calls `acquire` and `getDownload` through the gateway for the core
/// acquisition controller.
final class GatewayAcquirePort
    implements AcquirePort, EntitlementPort, PluginGenerationPort {
  /// [issuer] is the app's one [SpendConfirmationIssuer]; [secrets] is the
  /// registry the plugin log redacts with (the same one the gateway got).
  GatewayAcquirePort(this._gateway, this._issuer, {SecretRegistry? secrets})
    : _redactor = SecretRedactor(secrets ?? InMemorySecretRegistry());

  final PluginGateway _gateway;
  final SpendConfirmationIssuer _issuer;
  final SecretRedactor _redactor;

  /// The redaction the acquisition audit store must be built with
  /// (`DriftAcquisitionAuditStore(redact: port.auditRedactor, ...)`): the
  /// plugin log's [SecretRedactor], so one redaction implementation exists.
  AcquisitionTextRedactor get auditRedactor => _redactor.redactText;

  @override
  PluginGeneration generationOf(String pluginId) =>
      _gateway.scheduler.generationOf(pluginId);

  @override
  Stream<String> get generationChanges => _gateway.scheduler.generationChanges;

  @override
  Future<AcquireAnswer> acquire(
    PluginTitle title,
    int credits,
    ApprovalRedeemed approval,
  ) async {
    // The cost asked for must be the one the user confirmed (the gateway
    // itself does not see a cost). A mismatch spends the approval too.
    if (credits != approval.credits) {
      approval.claim();
      return AcquireNotSent(
        GatewayErrorCode.confirmationRefused.wireName,
        reason: 'cost-changed',
      );
    }
    final confirmation = _issuer.issueForRedeemedApproval(approval);
    if (confirmation == null) {
      return AcquireNotSent(
        GatewayErrorCode.confirmationRefused.wireName,
        reason: 'spent',
      );
    }
    final result = await _gateway.acquire(
      title.pluginId,
      title.sourceId,
      confirmation.method.wireName,
      confirmation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => AcquireAccepted(
        pending: value.status == AcquireStatus.pending,
      ),
      GatewayFailure(:final error) => acquireAnswerForGatewayError(
        error,
        redact: (text) => _redactor.redactText(title.pluginId, text),
      ),
    };
  }

  /// A `getDownload` probe without a book id: the descriptor is validated by
  /// the gateway and nothing is stored.
  @override
  Future<EntitlementAnswer> verify(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    final result = await _gateway.getDownload(
      title.pluginId,
      title.sourceId,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess() => const EntitlementVerified(),
      GatewayFailure(:final error) =>
        error.code == GatewayErrorCode.notEntitled
            ? EntitlementDenied(reason: error.reason)
            : EntitlementUnknown(error.code.wireName, reason: error.reason),
    };
  }
}
