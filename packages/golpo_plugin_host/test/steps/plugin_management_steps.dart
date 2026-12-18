/// Step definitions for the non-UI `features/plugin-management/` scenarios
/// (task PLG-501), run by the plugin host package's domain suite.
///
/// Every phrase is a stub that throws [UnimplementedError] until the task that
/// implements its scenarios (PLG-513 and PLG-521) replaces it, so a scenario
/// that loses its `@wip` tag early fails loudly instead of reporting
/// "undefined". Steps that already exist elsewhere ("the device is offline",
/// "the app restarts", "App Store-safe mode is on", "the host supports API
/// {string}", and "nothing is staged", real in `unpacked_steps.dart`; "the
/// user installs from the package URL {string}", "the install is refused
/// with the message {string}" and "no request is made to {string}", real in
/// `release_server_steps.dart`) are reused, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every new step phrase used by the plugin-management features, with
/// `{string}` marking parameters. Keywords are not part of a match.
const _pluginManagementSteps = <String>[
  'a bundled plugin that has stored data',
  'a fresh app install with no stored plugins',
  'a last verified revocation list that revokes a plugin',
  'a package file whose bundle hash does not match its manifest',
  'a package signed by a publisher key that is not the first-party key',
  'a package signed by the Golpo first-party key',
  'a plugin package file is shared to the app',
  'a plugin with two downloaded books',
  'a signed-in account plugin',
  'a signed-in account plugin that the user has switched off',
  'a signed-in account plugin with keychain, storage, cookie and log entries',
  'a valid package waiting at the consent step',
  'an app update drops support for API major {string}',
  'an app update ships a revocation list marking that version as revoked for {string}',
  'an enabled plugin with a search in flight',
  'an installed account plugin with apiVersion {string} that has stored sign-in data',
  'an installed plugin that a revocation list has disabled',
  'an installed plugin that is enabled',
  'an installed signed plugin',
  'an installed signed plugin at version {string}',
  'an installed signed plugin that is running',
  'an update adds the network domain {string}',
  'an update from the pinned key keeps the same capabilities and domains',
  'an update package has the version {string}',
  'an update with the same id is signed by a different publisher key without a valid rotation statement',
  'both books remain playable in the library',
  'each bundled plugin has the first-party trust level labelled {string}',
  'no keychain entry, storage entry, cookie or log for that plugin id remains',
  'no new sign-in is required',
  'no plugin files, storage or settings remain for that plugin id',
  'no plugin that the last verified list revokes is loaded',
  'no request is made to any plugin directory or package host',
  'the add-plugin sources are resolved',
  'the app launches for the first time',
  'the bundled version is installed again',
  'the device is online',
  'the failure is reported in the app log',
  'the host classifies the package trust',
  'the host keeps the last verified list',
  'the in-flight call is cancelled',
  'the install is declined with the message {string}',
  'the install offers no way to continue',
  'the installed plugin list is unchanged',
  'the installed version is unchanged',
  'the local data is wiped',
  'the old version keeps running until the update is approved',
  'the package error is {string}',
  'the permission change lists {string}',
  'the plugin is disabled and its toggle is locked',
  'the plugin receives no calls',
  'the plugin receives no further calls',
  'the plugin remains disabled',
  'the plugin state is {string}',
  'the plugin\'s account data is retained',
  'the plugin\'s account status is unchanged',
  'the plugin\'s disabled reason reads {string}',
  'the publisher key is pinned for later updates of that plugin id',
  'the registry lists the bundled first-party plugins as installed and enabled',
  'the restored plugin has fresh, empty data',
  'the shipped revocation list fails verification against the first-party key',
  'the trust level is first-party with the label {string}',
  'the trust level is unverified with the warning',
  'the update can be applied with a single confirmation and no permission step',
  'the update is refused as a downgrade',
  'the update is refused with the message {string}',
  'the user cancels the install',
  'the user confirms removal of the plugin',
  'the user installs a plugin with apiVersion {string}',
  'the user installs from that package file',
  'the user is told that the store session could not be signed out remotely',
  'the user removes that bundled plugin',
  'the user restores the built-in plugins',
  'the user switches the plugin back on',
  'the user switches the plugin off',
];

/// Registers the plugin-management steps, all failing stubs for now.
void registerPluginManagementSteps(StepRegistry registry) {
  for (final step in _pluginManagementSteps.toSet()) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
