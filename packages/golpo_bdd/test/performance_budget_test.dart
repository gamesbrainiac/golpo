@Timeout(Duration(seconds: 30))
library;

import 'dart:io' show Platform;

import 'package:golpo_bdd/performance_budget.dart';
import 'package:test/test.dart';

void main() {
  test('the allowance is exactly 50 percent', () {
    expect(ciPerformanceAllowance, 1.5);
  });

  group('isCiEnvironment', () {
    test('CI unset is a developer machine', () {
      expect(isCiEnvironment({}), isFalse);
    });

    test('CI=true is CI', () {
      expect(isCiEnvironment({'CI': 'true'}), isTrue);
      expect(isCiEnvironment({'CI': '1'}), isTrue);
    });

    test('CI=false, CI=0 and an empty CI are a developer machine', () {
      for (final v in ['false', 'FALSE', '0', '', ' ']) {
        expect(isCiEnvironment({'CI': v}), isFalse, reason: '"$v"');
      }
    });
  });

  group('budget in this process', () {
    // Run both ways: `dart test` and `CI=true dart test`.
    final ci = isCiEnvironment(Platform.environment);

    test('onCi follows the environment', () {
      expect(onCi, ci);
    });

    test('budget returns the reference, or the reference times 1.5 on CI', () {
      expect(
        budget(const Duration(milliseconds: 200)),
        ci
            ? const Duration(milliseconds: 300)
            : const Duration(milliseconds: 200),
      );
    });

    test(
      'budgetOf returns the reference, or the reference times 1.5 on CI',
      () {
        expect(budgetOf(50), ci ? 75 : 50);
      },
    );
  });
}
