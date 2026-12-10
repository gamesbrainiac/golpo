// `acquire` result contract (task 4.6): `{ status: 'owned' | 'pending' }`.
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

ContractRejection _rejected(Object? json) {
  final r = validateAcquireResult(json);
  expect(r, isA<ContractRejected<PluginAcquireResult>>(), reason: '$r');
  return (r as ContractRejected<PluginAcquireResult>).rejection;
}

void main() {
  test('owned and pending are accepted without issues', () {
    for (final status in AcquireStatus.values) {
      final r = validateAcquireResult({'status': status.wireName});
      expect(r, isA<ContractAccepted<PluginAcquireResult>>());
      final accepted = r as ContractAccepted<PluginAcquireResult>;
      expect(accepted.value, PluginAcquireResult(status));
      expect(accepted.issueCount, 0);
    }
  });

  test('extra fields are ignored, a cost or balance among them', () {
    final r = validateAcquireResult({
      'status': 'owned',
      'creditsSpent': 0,
      'creditBalance': 99,
    });
    expect(r.valueOrNull, const PluginAcquireResult(AcquireStatus.owned));
  });

  test('a non-object, missing, mistyped or unknown status is rejected', () {
    expect(_rejected(null).reason, ContractReason.notAnObject);
    expect(_rejected('owned').reason, ContractReason.notAnObject);
    expect(_rejected(const <Object?>[]).reason, ContractReason.notAnObject);
    expect(
      _rejected(const <String, Object?>{}).reason,
      ContractReason.missingField,
    );
    expect(_rejected({'status': true}).reason, ContractReason.wrongType);
    for (final s in ['bought', 'OWNED', 'free', 'credit', '']) {
      final rejection = _rejected({'status': s});
      expect(rejection.reason, ContractReason.unknownValue, reason: s);
      expect(rejection.path, 'status');
      expect(rejection.faultReason, invalidOutputReason);
    }
  });
}
