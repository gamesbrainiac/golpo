/// Runs parsed Gherkin scenarios against a step registry and reports results.
library;

import 'dart:convert';
import 'dart:io';

import '../steps/registry.dart';
import 'gherkin.dart';

enum ScenarioStatus { passed, failed, skipped, undefined, ambiguous }

class ScenarioResult {
  const ScenarioResult({
    required this.feature,
    required this.scenario,
    required this.file,
    required this.line,
    required this.tags,
    required this.status,
    this.message = '',
  });

  final String feature;
  final String scenario;
  final String file;
  final int line;
  final List<String> tags;
  final ScenarioStatus status;
  final String message;

  bool get isFailure =>
      status == ScenarioStatus.failed ||
      status == ScenarioStatus.undefined ||
      status == ScenarioStatus.ambiguous;

  Map<String, Object?> toJson() => {
    'feature': feature,
    'scenario': scenario,
    'file': file,
    'line': line,
    'tags': tags,
    'status': status.name,
    'message': message,
  };
}

/// Task id tags such as `@FND-208`, which follow `@wip`.
final _taskIdTag = RegExp(r'^@[A-Za-z]+-\d+$');

/// Returns the reason a scenario with [tags] must be skipped, or null to run
/// it. Mirrors the shared tag rules in `tools/bdd/tags.mjs` (keep in step):
/// `@wip @<task-id>` is deferred, `@owner-run` is never executed, and `@host`
/// is skipped when [inContainer] (default: `GOLPO_IN_CONTAINER=1`).
String? shouldSkip(Set<String> tags, {bool? inContainer}) {
  if (tags.contains('@wip')) {
    final ids = tags.where(_taskIdTag.hasMatch).toList()..sort();
    if (ids.isEmpty) return 'deferred (@wip) but no task id was given';
    return 'deferred (@wip ${ids.first.substring(1)}): '
        'scenario waits for its task to land';
  }
  if (tags.contains('@owner-run')) {
    return 'owner-run (@owner-run): needs the owner, never run by agents or CI';
  }
  final container =
      inContainer ?? Platform.environment['GOLPO_IN_CONTAINER'] == '1';
  if (container && tags.contains('@host')) {
    return 'host-only (@host): skipped in the container';
  }
  return null;
}

/// Runs one scenario. Never throws: problems become the result status.
Future<ScenarioResult> runScenario(
  GherkinFeature feature,
  GherkinScenario scenario,
  StepRegistry registry,
) async {
  ScenarioResult result(ScenarioStatus status, [String message = '']) =>
      ScenarioResult(
        feature: feature.name,
        scenario: scenario.name,
        file: feature.file,
        line: scenario.line,
        tags: (scenario.tags.toList()..sort()),
        status: status,
        message: message,
      );

  final skipReason = shouldSkip(scenario.tags);
  if (skipReason != null) return result(ScenarioStatus.skipped, skipReason);

  final ctx = ScenarioContext(tags: scenario.tags);
  for (final step in scenario.steps) {
    final where = '${feature.file}:${step.line}';
    final found = registry.matches(step.text);
    if (found.isEmpty) {
      return result(
        ScenarioStatus.undefined,
        'Undefined step: "${step.text}" ($where)\n'
        'Remaining steps skipped. Implement it with:\n'
        '${stepSnippet(step.text)}',
      );
    }
    if (found.length > 1) {
      final patterns = found.map((m) => '  - ${m.$1.description}').join('\n');
      return result(
        ScenarioStatus.ambiguous,
        'Ambiguous step: "${step.text}" ($where) matches '
        '${found.length} step definitions:\n$patterns',
      );
    }
    final (definition, args) = found.single;
    ctx
      ..docString = step.docString
      ..table = step.table;
    try {
      await definition.handler(ctx, args);
    } catch (error, stack) {
      return result(
        ScenarioStatus.failed,
        'Step failed: ${step.keyword} ${step.text} ($where)\n$error\n$stack',
      );
    }
  }
  return result(ScenarioStatus.passed);
}

/// Serialises [results] to the JSON document consumed by `make bdd`.
String resultsToJson(List<ScenarioResult> results) {
  final counts = {for (final s in ScenarioStatus.values) s.name: 0};
  for (final r in results) {
    counts[r.status.name] = counts[r.status.name]! + 1;
  }
  return const JsonEncoder.withIndent('  ').convert({
    'suite': 'domain',
    'summary': {'total': results.length, ...counts},
    'results': [for (final r in results) r.toJson()],
  });
}

/// Writes [results] to the path in `GOLPO_BDD_RESULTS` when it is set.
void writeResultsIfRequested(List<ScenarioResult> results) {
  final path = Platform.environment['GOLPO_BDD_RESULTS'];
  if (path == null || path.isEmpty) return;
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('${resultsToJson(results)}\n');
}

/// Walks up from [start] to the directory containing `golpo.board.md`.
Directory findRepoRoot([Directory? start]) {
  var dir = (start ?? Directory.current).absolute;
  while (true) {
    if (File('${dir.path}/golpo.board.md').existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('golpo.board.md not found above ${start?.path ?? '.'}');
    }
    dir = parent;
  }
}

/// Top-level `features/**/*.feature` files of the repository, sorted.
List<File> discoverFeatureFiles(Directory repoRoot) {
  final dir = Directory('${repoRoot.path}/features');
  if (!dir.existsSync()) return [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.feature'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// Whether the scenario opts into the domain layer (feature or scenario tag).
bool isDomainScenario(GherkinScenario scenario) =>
    scenario.tags.contains('@domain');
