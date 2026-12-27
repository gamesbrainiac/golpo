import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/about_harness.dart';
import '../support/sign_in_harness.dart';

/// Usage: the plugin reads its sign-in callback address
///
/// The value the plugin's `host.auth.callbackUrl` gets, with the flavour of the
/// scenario passed as the app passes its own
/// (test/features/plugins/sign_in/sign_in_flavour_test.dart runs a plugin).
Future<void> thePluginReadsItsSigninCallbackAddress(WidgetTester tester) async {
  addTearDown(() => aboutFlavour = Flavour.open);
  final runtime = PluginRuntime(
    PluginBundle.fromManifest(callbackScenarioPlugin!, bundlePath: '/unused'),
    signInFlavour: aboutFlavour.signIn,
  );
  callbackScenarioAddress = runtime.hostValues['auth.callbackUrl'];
}
