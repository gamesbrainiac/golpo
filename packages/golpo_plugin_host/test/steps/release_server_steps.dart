/// Step stubs for the package download, repository install and link update
/// scenarios of `features/plugin-management/` (task PLG-514). Every phrase
/// throws [UnimplementedError] until the task named on its scenario
/// (PLG-515, PLG-516, PLG-517, PLG-518, PLG-519, PLG-613) makes it real
/// against `test/support/fake_release_server.dart`. Existing steps ("the user
/// installs from the package URL {string}", "nothing is staged", ...) are
/// reused, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

const _releaseServerSteps = <String>[
  'Retry is offered',
  'a package reached from the repository address {string}',
  'a plugin installed from a package file',
  'a plugin installed from the repository {string} at version {string}',
  'a signed plugin installed from the repository {string} at version {string}',
  'an unsigned plugin installed from the repository {string} at version {string}',
  'it states that Golpo will contact {string} to look for updates',
  "no request is made to the plugin's update source",
  'nothing is downloaded until the user chooses one',
  'the consent request is built for the install',
  'the consent screen is shown for the package',
  'the consent screen names the repository {string} and the release version {string}',
  'the download is aborted before the package is validated',
  'the fake release server answers the package URL with a body beyond the package size limit',
  'the fake release server answers {string} with a web page',
  'the fake release server has the repository {string} whose latest release {string} has one {string} asset',
  'the fake release server has the repository {string} whose latest release {string} has the {string} assets {string} and {string}',
  'the fake release server has the repository {string} with no release',
  'the fake release server limits requests to the repository {string}',
  'the fake release server redirects the package URL 6 times',
  'the fake release server redirects the package URL to {string}',
  'the fake release server serves a valid package behind 2 HTTPS redirects',
  "the fake release server's latest release is signed by a different publisher key without a valid rotation statement",
  "the fake release server's latest release of that repository adds the network domain {string}",
  "the fake release server's latest release of that repository contains version {string}",
  'the full consent request is shown again with the warning {string}',
  'the host checks that plugin for updates',
  'the host downloads and validates that asset',
  'the host explains which kinds of link it accepts',
  'the host follows 2 redirects and downloads the package',
  'the host lists the packages {string} and {string} by file name',
  'the host looks up the update source of that plugin',
  'the host runs its update checks',
  'the host says the repository could not be checked right now',
  'the host validates the downloaded package',
  'the install is refused with a message that the link could not be followed',
  'the installed version is still {string}',
  'the plugin has no update source',
  'the plugin is reported as having an update available',
  'the plugin states that updates must be installed by hand',
  'the risk tick is required',
  'the user installs from the link {string}',
  'the user installs from the repository address {string}',
  'the user taps Update',
  'the user turns off {string} for that plugin',
];

/// Registers the release-server steps, all failing stubs for now.
void registerReleaseServerSteps(StepRegistry registry) {
  for (final step in _releaseServerSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
