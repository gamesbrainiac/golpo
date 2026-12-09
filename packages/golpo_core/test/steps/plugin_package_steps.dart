/// Stub step definitions for the `plugin-package` feature files.
///
/// Every step throws [UnimplementedError] so a scenario that loses its `@wip`
/// tag before its task lands fails loudly instead of reporting "undefined".
/// They live here only because the plugin host package
/// (`packages/golpo_plugin_host/`) and its own domain runner do not exist yet;
/// they move to that package's step registry when it does (tasks 1.11, 1.16
/// and 1.21 of add-plugin-runtime turn them green).
library;

import 'package:golpo_core/golpo_core.dart';

import 'registry.dart';

/// Every step phrase used by `features/plugin-package/`, `{string}` marking
/// each quoted parameter. Keywords (Given/When/Then) are not part of a match.
const _pluginPackageSteps = <String>[
  'App Store-safe mode is on',
  'a manifest at {string} that names the bundle {string}',
  'a manifest text containing the key {string} twice with different values',
  'a manifest with fields:',
  'a package signed by a publisher key the host knows',
  'a package whose bundle has one byte changed after {string} was computed',
  'a package whose bundle hashes to the manifest\'s {string}',
  'a plugin declares apiVersion {string}',
  'a plugin package file signed by a key already on device',
  'a valid manifest',
  'a well-formed archive',
  'a well-formed archive whose entries would expand beyond 5 MB',
  'an archive with entries:',
  'an installed plugin',
  'an unpacked package directory with files:',
  'an unpacked package is offered',
  'an unpacked package signed by a publisher key the host knows',
  'an unpacked package whose bundle response grows past the 5 MB budget',
  'an unpacked package whose downloaded bundle differs from the manifest\'s {string}',
  'an unpacked package whose manifest and bundle download',
  'an unpacked package whose manifest declares apiVersion {string}',
  'an unpacked package whose manifest has no {string}',
  'an unpacked package whose manifest response exceeds 256 KB',
  'compatibility is checked',
  'integrity validation passes',
  'it can only be installed as unverified',
  'it can only be installed as unverified, outside App Store-safe mode',
  'its stored bundle file is modified',
  'nothing is staged',
  'nothing is written outside the staging area',
  'reinstall is offered',
  'the archive also contains the entry {string}',
  'the archive has no signature file',
  'the bundle cannot be found beside it',
  'the check fails with error {string} stating that a plugin update is required',
  'the check fails with error {string} stating that an app update is required',
  'the device is offline',
  'the files are staged as an archive would be',
  'the host aborts with error {string}',
  'the host checks the bundle hash',
  'the host does not parse the bundle',
  'the host fails with error {string}',
  'the host fetches nothing from {string}',
  'the host fetches {string}',
  'the host reads the archive',
  'the host reads the manifest',
  'the host refuses it with {string}',
  'the host refuses to load it',
  'the host rejects the package with error {string}',
  'the host rejects the package with error {string} naming {string}',
  'the host resolves the bundle',
  'the host stages the unpacked package',
  'the host stops extracting at the limit',
  'the host supports API {string}',
  'the host supports only API major {string}',
  'the host validates the package',
  'the host verifies the signature',
  'the install fails with error {string}',
  'the manifest declares a setting {string} of type {string} with default {string}',
  'the manifest declares a setting {string} of type {string} with default {string} and options {string}',
  'the manifest declares capabilities {string}',
  'the manifest declares network permissions {string}',
  'the manifest declares no sign-in domains',
  'the manifest declares secure storage {string}',
  'the manifest declares sign-in domains {string}',
  'the manifest is altered after signing',
  'the manifest is validated',
  'the manifest omits {string}',
  'the manifest sets {string} to {string}',
  'the manifest\'s keys are reordered without changing values',
  'the package is attributed to that publisher',
  'the package is not shown as unverified',
  'the package is treated as unsigned',
  'the package proceeds to manifest validation',
  'the permission summary lists no secure storage access',
  'the plugin is compatible and receives API {string} behaviour',
  'the plugin is marked as {string}',
  'the plugin is never asked for audiobook search results or downloads',
  'the plugin is never asked for search results',
  'the plugin is next loaded',
  'the plugin is recorded as able to search for and provide ebook files as well as audiobooks',
  'the plugin is recorded with capabilities {string}',
  'the plugin\'s allowlist records {string}',
  'the plugin\'s sign-in domains record {string}',
  'the request for {string} answers HTTP 503',
  'the request for {string} answers not found',
  'the request for {string} times out',
  'the setting {string} is available to the settings screen',
  'the validation result lists error {string} for field {string}',
  'validation completes and reports the package as valid with its publisher',
  'validation fails with error {string}',
  'validation fails with error {string} explaining that credentials must use sign-in',
  'validation fails with error {string} for field {string}',
  'validation fails with error {string} naming {string}',
  'validation passes',
];

/// Registers the plugin-package steps: real ones first, then the failing
/// stubs of scenarios still tagged `@wip`.
void registerPluginPackageSteps(StepRegistry registry) {
  registry
    ..define('a package rejected with error {string}', (ctx, args) {
      final code = PackageErrorCode.fromCode(args[0]! as String);
      if (code == null) {
        throw StateError('Unknown package error code ${args[0]}');
      }
      ctx['error'] = PackageError(code);
    })
    ..define('the error message is read', (ctx, args) {
      final error = ctx['error'];
      if (error is! PackageError) {
        throw StateError('No package error to read a message from');
      }
      ctx['message'] = error.message;
    })
    ..define(
      'the message explains in plain language that the plugin could not be '
      'verified and should not be trusted',
      (ctx, args) {
        final message = '${ctx['message']}'.toLowerCase();
        for (final phrase in [
          'could not be verified',
          'should not be trusted',
        ]) {
          if (!message.contains(phrase)) {
            throw StateError('Message lacks "$phrase": $message');
          }
        }
        for (final leak in ['exception', 'stack', '#0', 'package:']) {
          if (message.contains(leak)) {
            throw StateError('Message leaks technical text "$leak": $message');
          }
        }
      },
    );
  for (final step in _pluginPackageSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
