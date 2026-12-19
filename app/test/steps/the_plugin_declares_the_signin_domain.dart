import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin declares the sign-in domain {'login.mockstore.test'}
Future<void> thePluginDeclaresTheSigninDomain(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.consent.signIn = [param1];
}
