/// The `@domain` Gherkin suite, shared by every package that runs part of it.
///
/// Domain scenarios are split between packages because the dependency graph
/// points one way: `golpo_plugin_host` depends on `golpo_core`, so steps that
/// need the plugin host cannot live in `golpo_core`'s tests. Each package has
/// a thin `test/bdd/domain_features_test.dart` that calls [runDomainSuite]
/// with its own step registry; [domainSuiteOf] decides, from the feature
/// file's path alone, which package runs a scenario, so every
/// `@domain` scenario runs in exactly one suite.
library;

import 'dart:io';

import 'package:test/test.dart';

import 'gherkin.dart';
import 'registry.dart';
import 'runner.dart';

/// A package that runs a share of the `@domain` scenarios.
enum DomainSuite {
  /// `packages/golpo_core`: every capability not listed below.
  core,

  /// `packages/golpo_plugin_host`: the plugin runtime capabilities.
  pluginHost,
}

/// Capabilities (directories under `features/`) whose domain steps need the
/// plugin host package.
const pluginHostCapabilities = <String>{
  'plugin-package',
  'plugin-sandbox',
  'plugin-host-api',
  'plugin-management',
  'plugin-gutenberg',
  'plugin-librivox',
  'plugin-open-library',
};

/// Feature files whose domain steps need the plugin host package while the
/// rest of their capability runs in `golpo_core`.
const pluginHostFeatures = <String>{
  'features/book-details/filling-missing-details.feature',
};

/// The capability of a feature at [featureFile] (`features/<capability>/...`,
/// relative to the repository root), or null elsewhere. Each domain scenario
/// is tagged with it in package:test, so `dart test --tags <capability>`
/// selects it; declare the tags in the running package's `dart_test.yaml`.
String? capabilityOf(String featureFile) {
  final parts = featureFile.split('/');
  return parts.length > 2 && parts.first == 'features' ? parts[1] : null;
}

/// The scenario tag of a security regression. Such a scenario is also tagged
/// `security` in package:test, so `dart test --tags security` runs it with
/// the package's other security tests.
const securityTag = '@security';

/// The package:test tags of [scenario] in [feature].
List<String> testTagsOf(GherkinFeature feature, GherkinScenario scenario) => [
  ?capabilityOf(feature.file),
  if (scenario.tags.contains(securityTag)) securityTag.substring(1),
];

/// The suite that runs the scenarios of [featureFile], a path relative to the
/// repository root (`features/<capability>/...`).
DomainSuite domainSuiteOf(String featureFile) {
  final capability = capabilityOf(featureFile) ?? '';
  return pluginHostCapabilities.contains(capability) ||
          pluginHostFeatures.contains(featureFile)
      ? DomainSuite.pluginHost
      : DomainSuite.core;
}

/// Declares one `test` per `@domain` scenario owned by [suite] and writes the
/// results to `GOLPO_BDD_RESULTS` when set (read by `tools/bdd/run.mjs`).
///
/// Call it from a test file's `main`.
void runDomainSuite({
  required DomainSuite suite,
  required StepRegistry registry,
}) {
  final root = findRepoRoot();
  final results = <ScenarioResult>[];

  final planned = <(GherkinFeature, GherkinScenario)>[];
  final parseErrors = <GherkinParseException>[];
  for (final file in discoverFeatureFiles(root)) {
    final relative = file.path.substring(root.path.length + 1);
    if (domainSuiteOf(relative) != suite) continue;
    try {
      final feature = parseFeature(file.readAsStringSync(), file: relative);
      for (final scenario in feature.scenarios) {
        if (isDomainScenario(scenario)) planned.add((feature, scenario));
      }
    } on GherkinParseException catch (e) {
      parseErrors.add(e);
    }
  }

  stdout.writeln(
    'Domain BDD (${suite.name}): found ${planned.length} @domain '
    'scenario(s).',
  );

  for (final error in parseErrors) {
    test('parse ${error.file}', () => fail(error.toString()));
  }

  group('domain features', () {
    for (final (feature, scenario) in planned) {
      final skipReason = shouldSkip(scenario.tags);
      test(
        '${feature.name}: ${scenario.name}',
        () async {
          final result = await runScenario(feature, scenario, registry);
          results.add(result);
          if (result.isFailure) fail(result.message);
        },
        skip: skipReason,
        tags: testTagsOf(feature, scenario),
      );
      if (skipReason != null) {
        results.add(
          ScenarioResult(
            feature: feature.name,
            scenario: scenario.name,
            file: feature.file,
            line: scenario.line,
            tags: scenario.tags.toList()..sort(),
            status: ScenarioStatus.skipped,
            message: skipReason,
          ),
        );
      }
    }
  });

  tearDownAll(() => writeResultsIfRequested(results));
}
