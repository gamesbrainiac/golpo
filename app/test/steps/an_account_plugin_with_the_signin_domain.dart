import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: an account plugin {'Mock Store'} with the sign-in domain {'accounts.example.org'}
Future<void> anAccountPluginWithTheSigninDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  signInScenario = SignInHarness(
    manifest: signInTestManifest(name: param1, signIn: [param2]),
  );
  signInScenarioDomain = null;
}
