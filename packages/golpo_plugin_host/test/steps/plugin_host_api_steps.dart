/// Step definitions for the host-services `plugin-host-api` feature files
/// (`features/plugin-host-api/host-services-*.feature`, task PLG-301), run by
/// the plugin host package's domain suite (`domainSuiteOf` in `golpo_bdd`).
///
/// Every phrase is a stub that throws [UnimplementedError] until the task that
/// implements its scenarios (PLG-302 to PLG-308, PLG-313, PLG-408) replaces it,
/// so a scenario that loses its `@wip` tag early fails loudly instead of
/// reporting "undefined". Steps that already exist in the plugin-package or
/// plugin-sandbox files ("the plugin is loaded", "the host supports API
/// {string}", "a plugin declares apiVersion {string}") are reused, not
/// redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every new step phrase used by the host-services features, with `{string}`
/// and `{int}` marking parameters. Keywords are not part of a match.
const _pluginHostApiSteps = <String>[
  // Host object and versioning.
  'the plugin assigns {string} or adds a property to the host object',
  'the assignment has no effect',
  'the host\'s own calls are unaffected',
  'a plugin without the {string} permission',
  'a plugin that does not declare the {string} capability',
  'the plugin reads {string}',
  'it reads {string}',
  'it is undefined',
  'no sign-in sheet can be opened by that plugin',
  // Fetch.
  'a plugin allowed to fetch from {string}',
  'a plugin allowed to fetch from {string} and {string}',
  'the plugin fetches {string}',
  'the plugin fetches {string} with the header {string} set to {string}',
  'the plugin fetches {string} with no User-Agent or one with control characters',
  'the promise resolves with the response status, headers and body',
  'the promise rejects with network reason {string}',
  'the promise rejects promptly with network reason {string}',
  'no DNS lookup or connection is made',
  'no connection is made',
  'the server receives the User-Agent {string}',
  'the server at {string} redirects to {string}',
  '{string} is not contacted',
  'the host name {string} resolves to {string}',
  'the host name {string} resolves only to {string} or {string}',
  'the redirected request carries no {string} header',
  'an allowed server streams a {int} MB body',
  'the host stops reading at {int} MB',
  'the device has no connectivity',
  // Cookies between plugins.
  'plugin {string} and plugin {string} are both allowed to fetch from {string}',
  'plugin {string} is sent a cookie by {string}',
  'plugin {string} fetches {string}',
  'the request from plugin {string} carries no cookie from plugin {string}',
  // Key-value storage.
  'the plugin stores the key {string} with the value {string}',
  'the app restarts',
  'reading the key {string} from storage resolves to {string}',
  'plugin {string} has stored the key {string}',
  'plugin {string} reads the key {string} from storage',
  'it receives null',
  'a plugin whose storage holds data close to the {int} MB limit',
  'a set would take its storage above {int} MB',
  'the call rejects with plugin-fault reason {string}',
  'the existing data is unchanged',
  // Secure storage.
  'an account plugin with the {string} permission',
  'the plugin sets the secure key {string} to a token',
  'the value is stored in the platform secure store',
  'the value is not in the app database or plugin storage',
  'plugin {string} has stored the secure key {string}',
  'a different plugin with secure storage reads the secure key {string}',
  // Settings.
  'a plugin that declares the setting {string} with the default {string}',
  'the user has never changed {string}',
  'the plugin reads the setting {string}',
  'it receives {string}',
  'it receives undefined',
];

/// Registers the plugin-host-api host-services steps, all failing stubs for
/// now.
void registerPluginHostApiSteps(StepRegistry registry) {
  for (final step in _pluginHostApiSteps.toSet()) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
