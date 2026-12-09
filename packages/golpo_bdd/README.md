`golpo_bdd` is a dev-only package holding the pure-Dart Gherkin runner that runs the `@domain` scenarios under `features/`, plus shared BDD fixtures such as the plugin package fixture builder.
Each Dart package that runs domain scenarios (`golpo_core`, `golpo_plugin_host`) has a thin `test/bdd/domain_features_test.dart` calling `runDomainSuite` with its own steps; `domainSuiteOf` assigns every feature file to exactly one of them, and `tools/bdd/run.mjs` merges their results.
It must not depend on any other Golpo package, so every package can use it without a dependency cycle.
