/// The `getAccount` result (task 4.2).
///
/// ```text
/// { signedIn: bool, displayName?: string, creditBalance?: int >= 0,
///   ownedCount?: int >= 0 }
/// ```
///
/// A result that is not an object or lacks a boolean `signedIn` is rejected.
/// Optional fields are dropped alone when invalid. A signed-out summary
/// carries no other field: they are ignored even when valid.
library;

import 'contract_limits.dart';
import 'contract_reader.dart';
import 'contract_result.dart';

/// Validated account summary.
final class PluginAccountSummary {
  const PluginAccountSummary({
    required this.signedIn,
    this.displayName,
    this.creditBalance,
    this.ownedCount,
  });

  final bool signedIn;
  final String? displayName;
  final int? creditBalance;
  final int? ownedCount;

  @override
  bool operator ==(Object other) =>
      other is PluginAccountSummary &&
      other.signedIn == signedIn &&
      other.displayName == displayName &&
      other.creditBalance == creditBalance &&
      other.ownedCount == ownedCount;

  @override
  int get hashCode =>
      Object.hash(signedIn, displayName, creditBalance, ownedCount);

  @override
  String toString() => 'PluginAccountSummary(signedIn: $signedIn)';
}

/// Validates the result of `getAccount`.
ContractResult<PluginAccountSummary> validateAccountSummary(Object? json) {
  final r = ObjectReader.of(json, '');
  if (r == null) {
    return const ContractRejected(
      ContractRejection(ContractReason.notAnObject, ''),
    );
  }
  final signedIn = r.boolean('signedIn', required: true);
  if (signedIn == null) {
    return ContractRejected(
      ContractRejection(
        r.fatal?.reason ?? ContractReason.wrongType,
        'signedIn',
      ),
    );
  }
  if (!signedIn) {
    return const ContractAccepted(PluginAccountSummary(signedIn: false));
  }
  final summary = PluginAccountSummary(
    signedIn: true,
    displayName: r.text(
      'displayName',
      maxLength: ContractLimits.displayNameMaxLength,
    ),
    creditBalance: r.integer('creditBalance'),
    ownedCount: r.integer('ownedCount'),
  );
  return (IssueLog()..addAll(r.issues)).accept(summary);
}
