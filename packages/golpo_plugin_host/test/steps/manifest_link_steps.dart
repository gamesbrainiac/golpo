/// Failing step stubs for the manifest-link, manifest-file and
/// manifest-release scenarios of `features/plugin-management/
/// manifest_link.feature` (task PLG-522). PLG-523, PLG-524, PLG-525, PLG-526
/// and PLG-527 replace them; each throws [UnimplementedError] until then.
/// The existing steps they share ("nothing is staged", "the install is
/// refused with the message {string}", "no request is made to {string}",
/// "the risk tick is required", "the user installs from the repository
/// address {string}", ...) are reused, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

const _manifestLinkSteps = <String>[
  'a manifest.json shared to the app that names the bundle {string}',
  'a later update check compares the manifest\'s version and applies the link update rules',
  'no manifest link, manifest file or manifest-release entry point is offered',
  "no request is made for the release's manifest.json",
  'no way to install it is offered',
  'the consent request carries the warning {string}',
  'the consent request states that Golpo will contact {string} to look for updates',
  'the fake release server has the repository {string} whose latest release {string} has {string} and {string} but no ".golpo" asset',
  'the fake release server has the repository {string} whose latest release {string} has {string} but not the bundle it names',
  'the fake release server has the repository {string} whose latest release {string} has a ".golpo" asset and also {string} and {string}',
  'the fake release server serves the manifest {string} that names a bundle on the host {string}',
  'the fake release server serves the manifest {string} whose bundle {string} is not found beside it',
  'the fake release server serves the manifest {string} with the bundle {string} beside it matching its hash',
  'the host uses the ".golpo" asset',
  'the host validates the manifest and bundle assets as an unpacked package',
  'the host validates the manifest and bundle pair',
  'the host validates the unpacked package',
  'the install consent screen is shown for the unpacked package',
  'the manifest link has no signature',
  "the user picks a bundle file that does not match the manifest's hash",
  "the user picks the bundle file {string} that matches the manifest's hash",
  'the user installs from the manifest link {string}',
];

/// Registers the manifest-link stubs.
void registerManifestLinkSteps(StepRegistry registry) {
  for (final step in _manifestLinkSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
