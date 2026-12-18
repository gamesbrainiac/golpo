/// Failing step stubs for the "Installing a plugin id that is already
/// installed", "Newer bundled version after an app update" and "Unsigned
/// release of a signed plugin" scenarios (task PLG-529). PLG-530 and PLG-519
/// replace them; each throws [UnimplementedError] until then.
library;

import 'package:golpo_bdd/golpo_bdd.dart';

const _sameIdInstallSteps = <String>[
  'a file install delivers a newer version signed by the pinned key',
  'a link install delivers a package signed by a different key for that plugin id',
  'an app update ships a newer first-party-signed version of that plugin with the same permissions',
  'an installed signed plugin that has stored data',
  "the fake release server's latest release is unsigned",
  'the app launches after that update',
  'the host shows the package as an update of the installed plugin',
  'the installed plugin and its data are unchanged',
  'the installed version keeps running',
  'the newer version replaces the installed one',
  'the permission changes are listed when there are any',
  "the plugin's data and sign-in are kept",
  'the same-id install is refused with the message {string}',
  'the user opens an unsigned package whose id equals that plugin',
];

/// Registers the same-id install stubs.
void registerSameIdInstallSteps(StepRegistry registry) {
  for (final step in _sameIdInstallSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
}
