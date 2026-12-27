/// Steps of "Plugins of the store edition"
/// (`features/plugin-management/store-edition-plugins.feature`; the change
/// `open-store-plugins`, design D3 and D5). Written as failing stubs by
/// OSP-101; OSP-103 makes them real.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

/// Registers the store edition steps.
void registerStoreEditionSteps(StepRegistry registry) {
  for (final step in const [
    'a fresh installation of the store edition',
    'the store edition launches',
    'the store edition has no plugin installed',
    'no plugin code runs and no request is made for a plugin',
    'an offered entry whose package is not signed by the first-party key',
    'the user installs that offered entry',
    'the offered install is refused before the consent screen',
    'nothing of the offered package is stored',
    'a store installation with LibriVox installed',
    'the user removes LibriVox and restarts the store edition',
    'LibriVox is offered and not installed',
    'a store installation from which the user removed LibriVox',
    'the user installs LibriVox from the offered plugins',
    'the consent screen was shown for LibriVox',
    'LibriVox starts with its default settings and no stored key',
    'a store installation with LibriVox installed and "Download from" set to '
        'TorBox',
    'the store edition is updated and launched',
    'LibriVox is still installed and enabled with the same settings and '
        'stored key',
    'a store installation from which the user removed Open Library',
    'Open Library is offered and not installed',
    'a plugin that is new in the update is offered and not installed',
  ]) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}
