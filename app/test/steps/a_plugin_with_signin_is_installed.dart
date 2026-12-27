import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: a plugin with sign-in is installed
Future<void> aPluginWithSigninIsInstalled(WidgetTester tester) async {
  callbackScenarioPlugin = signInTestManifest();
}
