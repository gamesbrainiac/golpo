import 'package:golpo_bdd/golpo_bdd.dart';

import '../steps/steps.dart';

/// Runs the `@domain` scenarios owned by `golpo_plugin_host` (the plugin
/// runtime capabilities, see `domainSuiteOf`).
void main() => runDomainSuite(
  suite: DomainSuite.pluginHost,
  registry: buildHostDomainRegistry(),
);
