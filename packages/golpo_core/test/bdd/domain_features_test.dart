import 'dart:io';

import 'package:test/test.dart';

import '../steps/steps.dart';
import 'gherkin.dart';
import 'runner.dart';

void main() {
  final root = findRepoRoot();
  final registry = buildDomainRegistry();
  final results = <ScenarioResult>[];

  final planned = <(GherkinFeature, GherkinScenario)>[];
  final parseErrors = <GherkinParseException>[];
  for (final file in discoverFeatureFiles(root)) {
    final relative = file.path.substring(root.path.length + 1);
    try {
      final feature = parseFeature(file.readAsStringSync(), file: relative);
      for (final scenario in feature.scenarios) {
        if (isDomainScenario(scenario)) planned.add((feature, scenario));
      }
    } on GherkinParseException catch (e) {
      parseErrors.add(e);
    }
  }

  stdout.writeln('Domain BDD: found ${planned.length} @domain scenario(s).');

  for (final error in parseErrors) {
    test('parse ${error.file}', () => fail(error.toString()));
  }

  group('domain features', () {
    for (final (feature, scenario) in planned) {
      final skipReason = shouldSkip(scenario.tags);
      test('${feature.name}: ${scenario.name}', () async {
        final result = await runScenario(feature, scenario, registry);
        results.add(result);
        if (result.isFailure) fail(result.message);
      }, skip: skipReason);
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
