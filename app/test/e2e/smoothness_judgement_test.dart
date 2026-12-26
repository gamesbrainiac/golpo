// The rules of the journey `plugin-isolation` applied to the figures of real
// runs on the tablet: the fault that task 2.20 fixed must be found, and what
// the runs after the fix still show must stay visible.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/smoothness.dart';

const _runaways = ['loop', 'memory', 'hostCalls', 'hashing', 'wedged worker'];

final _line = RegExp(
  r'^(\S.*?) +audio loss ([\d.]+) ms, underruns (\d+); (\d+) frames, '
  r'dropped ([\d.]+) %, p90 ([\d.]+) ms, '
  r'longest without a picture ([\d.]+) ms$',
);

/// The recorded runs, by title, each with its phases by name.
Map<String, Map<String, Smoothness>> _recorded() {
  final runs = <String, Map<String, Smoothness>>{};
  late Map<String, Smoothness> run;
  for (final line in File(
    'test/e2e/fixtures/plugin_isolation_runs.txt',
  ).readAsLinesSync()) {
    if (line.startsWith('== ')) runs[line.substring(3)] = run = {};
    final m = _line.firstMatch(line);
    if (m == null) continue;
    Duration ms(int group) =>
        Duration(microseconds: (double.parse(m[group]!) * 1000).round());
    run[m[1]!] = Smoothness(
      audioLoss: ms(2),
      underruns: int.parse(m[3]!),
      alwaysPlaying: true,
      frames: int.parse(m[4]!),
      missedShare: double.parse(m[5]!) / 100,
      p90: ms(6),
      longestInterval: ms(7),
    );
  }
  return runs;
}

Smoothness _with(Smoothness s, {required Duration audioLoss}) => Smoothness(
  audioLoss: audioLoss,
  underruns: s.underruns,
  alwaysPlaying: true,
  frames: s.frames,
  missedShare: s.missedShare,
  p90: s.p90,
  longestInterval: s.longestInterval,
);

void main() {
  final runs = _recorded();
  final before = runs.keys.firstWhere((t) => t.startsWith('before'));

  // Each run against its own warm control: in the earlier ones the first
  // control was still cold.
  List<String> judge(
    Map<String, Smoothness> run, {
    Map<String, Smoothness> changed = const {},
  }) => judgeRunaways(
    {for (final name in _runaways) name: changed[name] ?? run[name]!},
    (run['control after']!, run['control after']!),
  );

  test('all seven runs are there', () {
    expect(runs, hasLength(7));
    for (final run in runs.values) {
      expect(run.keys, containsAll([..._runaways, 'control after']));
    }
  });

  test('the hashing before the fix fails whatever it is compared with', () {
    final broken = runs[before]!['hashing']!;
    final problems = judgeRunaways({'hashing': broken}, (broken, broken));
    expect(problems, hasLength(3));
    expect(problems, everyElement(contains('never more than')));
    expect(judge(runs[before]!).join(), contains('hashing: dropped frames'));
  });

  for (final MapEntry(:key, :value) in runs.entries) {
    if (key == before) continue;
    // Not hidden: a plugin that computes costs these debug builds frames
    // beyond the allowance. Whether that is acceptable is not decided.
    test('$key: no sound lost, no slow or frozen frames, but dropped ones', () {
      expect(
        judge(value),
        everyElement(
          matches(r'^(loop|memory|hashing|wedged worker): dropped frames: '),
        ),
      );
    });
  }

  test('a cold first control makes a run not comparable', () {
    for (final MapEntry(:key, :value) in runs.entries) {
      expect(
        notComparable('the idle scene', (
          value['control before']!,
          value['control after']!,
        )),
        key.contains('warmed up') ? isEmpty : isNotEmpty,
        reason: key,
      );
    }
  });

  test('lost sound is found', () {
    final run = runs.values.last;
    final silent = _with(
      run['hostCalls']!,
      audioLoss: const Duration(milliseconds: 300),
    );
    expect(
      judge(run, changed: {'hostCalls': silent}),
      contains(startsWith('hostCalls: audio gap')),
    );
  });
}
