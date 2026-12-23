/// Step definitions for `features/plugin-package/secret-settings.feature` and
/// `features/plugin-host-api/secret-settings.feature` (task DBR-101), run by
/// the plugin host package's domain suite.
///
/// Every phrase is a stub that throws [UnimplementedError] until the task that
/// implements its scenarios (DBR-103, DBR-104 or DBR-108) replaces it, so a
/// scenario that loses its `@wip` tag early fails loudly instead of reporting
/// "undefined". Steps that already exist (settings, manifest, plugin-fault)
/// are reused, not redefined.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Every new step phrase used by the secret settings features.
const _secretSettingsSteps = <String>[
  'a plugin declaring apiVersion {string}',
  'a plugin that declares the secret setting {string}',
  'a plugin that declares the setting {string} of type {string}',
  'the user has set {string} to {string}',
  'the plugin reads host.settings.secret',
  'the plugin reads the secret {string}',
  'the plugin reads all settings and the setting {string}',
  'the plugin reads the secret {string} and logs a message that contains it',
  'the user exports a library backup',
  'validation passes in the app and in the SDK',
  'the error says a secret has no default',
  'the error says the type needs API 1.1',
  'it is a function',
  'host.apiVersion is {string}',
  'the SDK types make its use a compile error naming API 1.1',
  'the result of all settings has no {string} member',
  'reading the setting {string} gives null',
  'the stored log entry shows {string} in its place',
  'no file in the backup contains {string}',
];

/// Registers the secret settings steps (stubs).
void registerSecretSettingsSteps(StepRegistry registry) {
  for (final step in _secretSettingsSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
