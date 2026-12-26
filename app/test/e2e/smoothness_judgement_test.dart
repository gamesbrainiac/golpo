// The rules of the journey `plugin-isolation` applied to the figures of real
// runs on the tablet: the run with the fault that task 2.20 fixed must fail,
// the runs after the fix must pass.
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

Smoothness _with(Smoothness s, {double? missed, Duration? audioLoss}) =>
    Smoothness(
      audioLoss: audioLoss ?? s.audioLoss,
      underruns: s.underruns,
      alwaysPlaying: true,
      frames: s.frames,
      missedShare: missed ?? s.missedShare,
      p90: s.p90,
      longestInterval: s.longestInterval,
    );

void main() {
  final runs = _recorded();
  final before = runs.keys.firstWhere((t) => t.startsWith('before'));
  // Only the last run measured the busy core, once. The four earlier ones are
  // held against that figure and against their own warm control, the later one.
  final busy = runs.values.last['busy core']!;

  List<String> judge(
    Map<String, Smoothness> run, {
    Map<String, Smoothness> changed = const {},
  }) => judgeRunaways(
    {for (final name in _runaways) name: changed[name] ?? run[name]!},
    waiting: {'hostCalls'},
    controls: (run['control after']!, run['control after']!),
    busyCores: (busy, busy),
  );

  test('all five runs are there', () {
    expect(runs, hasLength(5));
    for (final run in runs.values) {
      expect(run.keys, containsAll([..._runaways, 'control after']));
    }
  });

  test('the run before the fix fails, for the hashing and nothing else', () {
    final problems = judge(runs[before]!);
    expect(problems, isNotEmpty);
    expect(problems, everyElement(startsWith('hashing: ')));
    expect(problems.join(), contains('dropped frames: 96.3 %'));
  });

  test('it fails however rough the busy core was', () {
    final broken = runs[before]!['hashing']!;
    final problems = judgeRunaways(
      {'hashing': broken},
      waiting: const {},
      controls: (broken, broken),
      busyCores: (broken, broken),
    );
    expect(problems, hasLength(3));
    expect(problems, everyElement(contains('never more than')));
  });

  for (final MapEntry(:key, :value) in runs.entries) {
    if (key == before) continue;
    test('no runaway fails in the run $key', () {
      expect(judge(value), isEmpty);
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

  group('the rules still catch', () {
    final run = runs.values.last;

    test('a waiting plugin that costs what a busy core costs', () {
      final problems = judge(run, changed: {'hostCalls': run['loop']!});
      expect(problems.single, startsWith('hostCalls: dropped frames'));
    });

    test('a computing plugin that costs more than a busy core', () {
      final problems = judge(
        run,
        changed: {'loop': _with(run['loop']!, missed: busy.missedShare + .06)},
      );
      expect(problems.single, startsWith('loop: dropped frames'));
    });

    test('lost sound, whatever the busy core did to it', () {
      final silent = _with(
        run['loop']!,
        audioLoss: const Duration(milliseconds: 300),
      );
      final problems = judgeRunaways(
        {'loop': silent},
        waiting: const {},
        controls: (run['control before']!, run['control after']!),
        busyCores: (silent, silent),
      );
      expect(problems.single, startsWith('loop: audio gap'));
    });

    test('the smoother busy core counts', () {
      final rough = _with(busy, missed: .49);
      final loop = _with(run['loop']!, missed: busy.missedShare + .06);
      expect(
        judgeRunaways(
          {'loop': loop},
          waiting: const {},
          controls: (run['control before']!, run['control after']!),
          busyCores: (rough, busy),
        ),
        isNotEmpty,
      );
    });
  });
}
