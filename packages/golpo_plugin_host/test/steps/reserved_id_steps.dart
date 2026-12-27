/// Steps of "Ids of the first-party plugins are reserved"
/// (`features/plugin-management/reserved-plugin-ids.feature`; the change
/// `open-store-plugins`, design D6). Written as failing stubs by OSP-101;
/// OSP-104 makes them real. "the install is refused with the message
/// {string}" is reused from `release_server_steps.dart`.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Registers the reserved-id steps.
void registerReservedIdSteps(StepRegistry registry) {
  for (final step in const [
    'LibriVox is bundled with the app and not installed',
    'the user opens an unsigned package whose id is {string}',
    'no consent screen was shown and nothing of that package is stored',
    'the user installs a first-party-signed package with the id {string} '
        'from a link',
    'the consent screen shows that package with the {string} badge',
  ]) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}
