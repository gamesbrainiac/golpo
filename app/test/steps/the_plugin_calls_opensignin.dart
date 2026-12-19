import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: the plugin calls openSignIn
Future<void> thePluginCallsOpensignin(WidgetTester tester) async {
  final h = signInScenario!;
  await h.pump(tester);
  await h.open(tester);
}
