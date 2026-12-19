import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/sign_in_harness.dart';

/// Usage: the call rejects with auth-required reason {'cancelled'}
Future<void> theCallRejectsWithAuthrequiredReason(
  WidgetTester tester,
  String param1,
) async {
  expect(
    signInScenario!.outcome,
    isA<HostCallError>()
        .having((e) => e.code, 'code', 'auth-required')
        .having((e) => e.reason, 'reason', param1),
  );
}
