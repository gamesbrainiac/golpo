import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:test/test.dart';

const _fixtures = 'test/fixtures';

GherkinFeature _load(String name) {
  final file = File(
    '${findRepoRoot().path}/packages/golpo_bdd/$_fixtures/$name',
  );
  return parseFeature(file.readAsStringSync(), file: '$_fixtures/$name');
}

/// Registry with the fixture steps; [log] records every executed step.
StepRegistry _registry(List<String> log) {
  final r = StepRegistry()
    ..given('a counter at {int}', (ctx, args) {
      log.add('given');
      ctx['n'] = args[0];
    })
    ..when('I add {int}', (ctx, args) {
      log.add('add');
      ctx['n'] = (ctx['n']! as int) + (args[0]! as int);
    })
    ..then('the counter is {int}', (ctx, args) {
      log.add('check');
      expect(ctx['n'], args[0]);
    })
    ..given('an ambiguous thing', (ctx, args) {})
    ..given(RegExp(r'^an ambiguous .*$'), (ctx, args) {})
    ..given('the following items:', (ctx, args) {
      ctx['table'] = ctx.table;
    })
    ..given('the note:', (ctx, args) {
      ctx['doc'] = ctx.docString;
    })
    ..then('the items total {int}', (ctx, args) {
      final rows = (ctx['table']! as List<List<String>>).skip(1);
      expect(rows.fold<int>(0, (s, row) => s + int.parse(row[1])), args[0]);
    })
    ..then('the note has {int} lines', (ctx, args) {
      expect((ctx['doc']! as String).split('\n'), hasLength(args[0]! as int));
      expect(ctx['doc'], 'first line\n  indented');
    })
    ..then(
      'the name is {string} and the ratio is {double} and the word is {word}',
      (ctx, args) {
        expect(args, ['Ada', 0.5, 'bare']);
      },
    );
  return r;
}

Future<ScenarioResult> _run(String file, [int index = 0, List<String>? log]) {
  final feature = _load(file);
  return runScenario(feature, feature.scenarios[index], _registry(log ?? []));
}

void main() {
  test('passing scenario with background', () async {
    final log = <String>[];
    final result = await _run('passing.feature', 0, log);
    expect(result.status, ScenarioStatus.passed);
    expect(log, ['given', 'add', 'check']);
    expect(result.feature, 'Fixture passing');
    expect(result.scenario, 'Passing scenario');
  });

  test(
    'undefined step fails and names text, file, line and a snippet',
    () async {
      final log = <String>[];
      final result = await _run('undefined.feature', 0, log);
      expect(result.status, ScenarioStatus.undefined);
      expect(result.message, contains('something nobody implemented happens'));
      expect(result.message, contains('undefined.feature:5'));
      expect(result.message, contains('{string} and {int}'));
      expect(log, ['given'], reason: 'remaining steps are skipped');
    },
  );

  test('ambiguous step lists every matching pattern', () async {
    final result = await _run('ambiguous.feature');
    expect(result.status, ScenarioStatus.ambiguous);
    expect(result.message, contains('an ambiguous thing'));
    expect(result.message, contains(r'^an ambiguous .*$'));
    expect(result.message, contains('ambiguous.feature:4'));
  });

  test('failing assertion fails and skips remaining steps', () async {
    final log = <String>[];
    final result = await _run('failing.feature', 0, log);
    expect(result.status, ScenarioStatus.failed);
    expect(result.message, contains('failing.feature:5'));
    expect(log, ['given', 'check']);
  });

  test('scenario outline expands one scenario per example row', () async {
    final feature = _load('outline.feature');
    expect(feature.scenarios.map((s) => s.name), [
      'Adding 1 and 2',
      'Adding 5 and 5',
    ]);
    for (final s in feature.scenarios) {
      final r = await runScenario(feature, s, _registry([]));
      expect(r.status, ScenarioStatus.passed, reason: r.message);
    }
    expect(feature.scenarios[1].steps.last.text, 'the counter is 10');
  });

  test('tags are inherited from the feature', () {
    final feature = _load('tags.feature');
    expect(feature.tags, {'@domain', '@area'});
    expect(feature.scenarios[0].tags, {'@domain', '@area', '@wip', '@FND-999'});
    expect(feature.scenarios[1].tags, {'@domain', '@area', '@extra'});
    expect(feature.scenarios.every(isDomainScenario), isTrue);
  });

  test('@wip scenarios are skipped with a reason', () async {
    final feature = _load('tags.feature');
    final result = await runScenario(
      feature,
      feature.scenarios[0],
      _registry([]),
    );
    expect(result.status, ScenarioStatus.skipped);
    expect(result.message, contains('@wip'));
    expect(result.message, contains('FND-999'));
    expect(shouldSkip({'@domain'}), isNull);
  });

  test('capabilityOf names the feature directory for test tags', () {
    expect(
      capabilityOf('features/playback-engine/seek-and-scrub.feature'),
      'playback-engine',
    );
    expect(capabilityOf('features/top.feature'), isNull);
    expect(capabilityOf('other/x/y.feature'), isNull);
  });

  group('shouldSkip', () {
    test('@wip needs a task id', () {
      expect(shouldSkip({'@wip', '@FND-208'}), contains('@wip FND-208'));
      expect(shouldSkip({'@wip'}), contains('no task id'));
      expect(shouldSkip({'@FND-208'}), isNull);
    });

    test('@owner-run is always skipped', () {
      expect(shouldSkip({'@owner-run'}), contains('owner-run'));
      expect(shouldSkip({'@owner-run'}, inContainer: true), isNotNull);
    });

    test('@host is skipped only in the container', () {
      expect(shouldSkip({'@host'}, inContainer: false), isNull);
      expect(shouldSkip({'@host'}, inContainer: true), contains('host-only'));
    });

    test('@wip wins over the other tags', () {
      expect(
        shouldSkip({'@host', '@wip', '@FND-1'}, inContainer: true),
        contains('@wip FND-1'),
      );
    });
  });

  test('data table and doc string arguments reach the step', () async {
    final result = await _run('args.feature');
    expect(result.status, ScenarioStatus.passed, reason: result.message);
    final step = _load('args.feature').scenarios.single.steps[1];
    expect(step.table, [
      ['name', 'qty'],
      ['apple', '3'],
      ['pear', '4'],
    ]);
  });

  test('parse error reports file and line', () {
    expect(
      () => _load('parse_error.feature'),
      throwsA(
        isA<GherkinParseException>()
            .having((e) => e.line, 'line', 5)
            .having(
              (e) => e.toString(),
              'text',
              startsWith('$_fixtures/parse_error.feature:5:'),
            ),
      ),
    );
  });

  test('results serialise to JSON with summary', () async {
    final results = [
      await _run('passing.feature'),
      await _run('undefined.feature'),
    ];
    final json = jsonDecode(resultsToJson(results)) as Map<String, dynamic>;
    final summary = json['summary'] as Map<String, dynamic>;
    expect(summary['total'], 2);
    expect(summary['passed'], 1);
    expect(summary['undefined'], 1);
    final first = (json['results'] as List).first as Map<String, dynamic>;
    expect(
      first.keys,
      containsAll([
        'feature',
        'scenario',
        'file',
        'line',
        'tags',
        'status',
        'message',
      ]),
    );
  });

  test('fixtures are not discovered as top-level features', () {
    final files = discoverFeatureFiles(findRepoRoot());
    expect(files.where((f) => f.path.contains('fixtures')), isEmpty);
  });
}
