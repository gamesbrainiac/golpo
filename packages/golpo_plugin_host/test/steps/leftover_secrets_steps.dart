/// Steps of "A fresh install inherits no stored secrets"
/// (`features/plugin-management/leftover-secrets.feature`; the change
/// `open-store-plugins`, design D6). Written as failing stubs by OSP-101;
/// OSP-105 makes them real.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Registers the leftover-secret steps.
void registerLeftoverSecretsSteps(StepRegistry registry) {
  for (final step in const [
    'the platform keychain still holds a key of {string} from a deleted '
        'installation of the app',
    'the user installs a plugin with the id {string}',
    'the plugin {string} finds no stored key',
  ]) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}
