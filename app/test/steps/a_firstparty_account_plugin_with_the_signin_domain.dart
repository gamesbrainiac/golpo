import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/sign_in_harness.dart';

/// Usage: a first-party account plugin {'Mock Store'} with the sign-in domain {'accounts.example.org'}
Future<void> aFirstpartyAccountPluginWithTheSigninDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  signInScenario = SignInHarness(
    manifest: signInTestManifest(name: param1, signIn: [param2]),
    trust: TrustLevel.firstParty,
  );
  signInScenarioDomain = null;
}
