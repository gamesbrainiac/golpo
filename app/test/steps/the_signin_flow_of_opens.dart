import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the sign-in flow of {'Mock Store'} opens
///
/// The account launcher the plugin screens use was asked to sign that plugin
/// in.
Future<void> theSigninFlowOfOpens(WidgetTester tester, String param1) async {
  expect(searchScenario.launcher.signIns, [sourceIdOf(param1)]);
}
