/// Shared pure-Dart Gherkin runner for Golpo's `@domain` BDD suites.
///
/// Dev-only: packages list it under `dev_dependencies` and import it from
/// their tests. The plugin package fixture is a separate library,
/// `package:golpo_bdd/plugin_package_fixture.dart`.
library;

export 'src/domain_suite.dart';
export 'src/gherkin.dart';
export 'src/registry.dart';
export 'src/runner.dart';
