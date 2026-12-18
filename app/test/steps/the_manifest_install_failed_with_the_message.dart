import 'package:flutter_test/flutter_test.dart';

import '../support/manifest_install_harness.dart';

/// Usage: the manifest install failed with the message {'The plugin file named in this manifest was not found next to it'}
///
/// Installs from a manifest link whose install the host refuses with the
/// outcome that has this plain message.
Future<void> theManifestInstallFailedWithTheMessage(
  WidgetTester tester,
  String message,
) async {
  manifestScenarioMessage = message;
  final rig = ManifestRig()..outcome = manifestOutcomeFor(message);
  await pumpManifestControls(tester, manifestEntry(rig));
  await installFromManifestLink(tester);
  expect(manifestErrorText(tester), message);
}
