/// The `acquire` result (task 4.6; plugin-host-api spec, "Host-confirmed
/// acquisition").
///
/// ```text
/// { status: "owned" | "pending" }
/// ```
///
/// A result that is not an object, lacks `status`, or names any other status
/// is rejected as a whole (`plugin-fault`, reason `invalid-output`). Other
/// fields are ignored. A plugin cannot report a cost or a balance here: what
/// was spent is the host's confirmed cost, and the balance is read with
/// `getAccount` (design D16).
library;

import 'contract_reader.dart';
import 'contract_result.dart';

/// What `acquire` says about the title afterwards.
enum AcquireStatus {
  /// The title is in the user's account now.
  owned('owned'),

  /// The store accepted the request and will grant the title later; the host
  /// learns the outcome from `getAccount` or `getDownload`.
  pending('pending');

  const AcquireStatus(this.wireName);

  final String wireName;
}

/// Validated `acquire` result.
final class PluginAcquireResult {
  const PluginAcquireResult(this.status);

  final AcquireStatus status;

  @override
  bool operator ==(Object other) =>
      other is PluginAcquireResult && other.status == status;

  @override
  int get hashCode => status.hashCode;

  @override
  String toString() => 'PluginAcquireResult(${status.wireName})';
}

/// Validates the result of `acquire`.
ContractResult<PluginAcquireResult> validateAcquireResult(Object? json) {
  final r = ObjectReader.of(json, '');
  if (r == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.notAnObject, ''),
    );
  }
  final raw = r.raw('status');
  if (raw == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.missingField, 'status'),
    );
  }
  if (raw is! String) {
    return const ContractRejected(
      ContractRejection(ContractReason.wrongType, 'status'),
    );
  }
  for (final status in AcquireStatus.values) {
    if (status.wireName == raw) {
      return ContractAccepted(PluginAcquireResult(status));
    }
  }
  return const ContractRejected(
    ContractRejection(ContractReason.unknownValue, 'status'),
  );
}
