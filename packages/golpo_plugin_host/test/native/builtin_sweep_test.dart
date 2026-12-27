/// One call of an engine built-in cannot outlive the CPU budget or a
/// cancellation (task 1.28 of add-plugin-runtime).
///
/// quickjs-ng asks its interrupt handler between bytecode instructions, not
/// inside its native loops: `[].reverse.call({length: 2 ** 53 - 1})` ran for
/// ever, and nothing can stop a Dart isolate that is stuck in compiled code.
/// Local patch `tools/quickjs/patches/0003-poll-in-long-builtins.patch` polls
/// in those loops. This test calls several hundred built-ins with hostile
/// input (`builtin_sweep_cases.dart`) at the shipped heap and stack limits,
/// in child processes that are killed when they hang.
///
/// Times are the sandbox's own CPU time. On the machine the patch was written
/// on the worst overshoot is about 35 ms (the last pass of the compiler over
/// a million statements), nearly all cases stay below 10 ms. The whole file
/// takes about 100 seconds, hence the long timeout.
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/policy.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

import '../support/native_child.dart';
import 'builtin_sweep_cases.dart';

/// What a call may use past its budget: several times the worst measured
/// value, for slow and loaded machines, and far below what the unpatched
/// engine needed (from half a second to for ever).
const _bound = Duration(milliseconds: 250);

/// Without a line from the child for this long, it hangs. Counted from its
/// first line: before that no engine code has run.
const _hang = Duration(seconds: 60);

/// How long the child may take to its first line, on a machine busy with
/// other work.
const _start = Duration(minutes: 3);

const _workers = 4;

/// Cases that ran for ever, or for minutes, before the patch.
const _worst = [
  'Array.reverse sparse',
  'Array.sort array-like',
  'BigInt toString',
  'RegExp compile lookbehind',
];

/// The package folder, whether the tests run from it or from the repository
/// root (as `tools/test.sh` does).
Directory get _packageDir {
  for (final d in [
    Directory.current,
    Directory('packages/golpo_plugin_host'),
  ]) {
    if (File('${d.path}/test/native/builtin_sweep_child.dart').existsSync()) {
      return d;
    }
  }
  throw StateError('package folder not found from ${Directory.current}');
}

/// The child, built once for all its runs.
late String _program;

typedef _Row = ({
  String name,
  int code,
  Duration used,
  Duration over,
  List<int> later,
  String text,
});

/// Runs [names] in one child process and returns its rows.
Future<List<_Row>> _child(String mode, List<String> names) async {
  final dir = Directory.systemTemp.createTempSync('golpo-sweep');
  addTearDown(() => dir.deleteSync(recursive: true));
  final list = File('${dir.path}/names')..writeAsStringSync(names.join('\n'));
  final p = await Process.start(_program, [mode, list.path]);
  final errors = p.stderr.transform(utf8.decoder).join();
  final rows = <_Row>[];
  var current = 'the start';
  var hung = false;
  var done = false;
  Timer arm(Duration limit) => Timer(limit, () {
    hung = true;
    p.kill(ProcessSignal.sigkill);
  });
  var dog = arm(_start);
  final lines = p.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  await for (final line in lines) {
    dog.cancel();
    dog = arm(_hang);
    final f = line.split('\t');
    switch (f.first) {
      case 'START':
        current = f[1];
      case 'RESULT':
        rows.add((
          name: f[1],
          code: int.parse(f[2]),
          used: Duration(microseconds: int.parse(f[3])),
          over: Duration(microseconds: int.parse(f[4])),
          later: [
            for (final c in f[5].split(','))
              if (c.isNotEmpty) int.parse(c),
          ],
          text: f[6],
        ));
      case 'DONE':
        done = true;
    }
  }
  final exit = await p.exitCode;
  dog.cancel();
  final stderr = await errors;
  expect(hung, isFalse, reason: 'no line in time: $current');
  expect(done, isTrue, reason: 'the child died ($exit) in $current:\n$stderr');
  return rows;
}

Future<List<_Row>> _sweep(String mode, List<String> names) async {
  final rows = await Future.wait([
    for (var w = 0; w < _workers && w < names.length; w++)
      _child(mode, [for (var i = w; i < names.length; i += _workers) names[i]]),
  ]);
  final all = rows.expand((r) => r).toList();
  expect({for (final r in all) r.name}, names.toSet());
  return all;
}

void _expectBounded(List<_Row> rows) {
  final slow = [
    for (final r in rows)
      if (r.over > _bound) '${r.name}: ${r.over} past the limit, ${r.text}',
  ];
  expect(slow, isEmpty);
  expect(
    [
      for (final r in rows)
        if (r.code < 0) '${r.name}: ${r.text}',
    ],
    isEmpty,
    reason: 'the setup of a case must work',
  );
}

void main() {
  setUpAll(() async {
    _program = await buildNativeChild(
      _packageDir,
      'test/native/builtin_sweep_child.dart',
    );
  });

  test('every built-in of the sweep ends within a small overshoot of its CPU '
      'budget', () async {
    final names = [for (final c in sweepCases) c.name];
    expect(names.toSet(), hasLength(names.length), reason: 'unique names');
    final rows = await _sweep('quick', names);
    _expectBounded(rows);
    // The sweep means something only if most calls are stopped by a limit.
    final stopped = rows.where(
      (r) => [
        r.code,
        ...r.later,
      ].any((c) => c == GOLPO_QJS_E_CPU_BUDGET || c == GOLPO_QJS_E_MEMORY),
    );
    expect(stopped.length, greaterThan(names.length * 3 ~/ 4));
  });

  test(
    'the worst ones end in the CPU-budget fault at the shipped budget',
    () async {
      final rows = await _sweep('shipped', _worst);
      _expectBounded(rows);
      for (final r in rows) {
        expect(r.code, GOLPO_QJS_E_CPU_BUDGET, reason: '$r');
        expect(r.used, greaterThanOrEqualTo(pluginCpuBudget), reason: '$r');
      }
    },
  );

  test('a cancellation stops them as fast', () async {
    final rows = await _sweep('cancel', [
      ..._worst,
      for (var i = 0; i < sweepCases.length; i += 12)
        if (!_worst.contains(sweepCases[i].name)) sweepCases[i].name,
    ]);
    _expectBounded(rows);
    for (final r in rows.where((r) => _worst.contains(r.name))) {
      expect(r.code, GOLPO_QJS_E_CANCELLED, reason: '$r');
    }
  });

  test('a fault in a full heap ends the call, not the process', () async {
    final rows = await _child('heaps', const []);
    expect(rows, hasLength(greaterThan(40)));
    for (final r in rows) {
      expect(r.code, GOLPO_QJS_E_MEMORY, reason: '$r');
    }
  });

  group('a built-in that swallows the fault does not let the code after it '
      'run', () {
    // `S.sort()` runs into the budget inside the built-in that turns every
    // exception into something else. The statement after it writes a log
    // line, which the host would see.
    const heavy = 'heavy()';
    const swallowers = {
      'a promise executor': 'new Promise(function () { $heavy; });',
      'Promise.resolve with a thenable getter':
          'Promise.resolve({ get then() { $heavy; } });',
      'a resolve function':
          'new Promise(function (r) { '
          'r({ get then() { $heavy; } }); });',
      'Promise.try': 'Promise.try && Promise.try(function () { $heavy; });',
      'Promise.all': 'Promise.all({ [Symbol.iterator]() { $heavy; } });',
      'an async function': '(async function () { $heavy; })();',
      'an async generator': '(async function* () { $heavy; })().next();',
      'Array.fromAsync':
          'Array.fromAsync && Array.fromAsync({ get length() { $heavy; } });',
      'closing an iterator':
          'try { for (var x of { [Symbol.iterator]() { return {'
          ' next() { return { done: false }; }, return() { $heavy; } }; } })'
          ' throw 1; } catch (e) {}',
      'a catch block that sees another error':
          'try { try { $heavy; } finally { null.x; } } catch (e) {}',
    };
    for (final MapEntry(key: name, value: js) in swallowers.entries) {
      for (final memory in [false, true]) {
        test('$name (${memory ? 'memory' : 'CPU'})', () {
          final sb = QuickJsSandbox.create();
          addTearDown(sb.free);
          sb.defineHost('log.info', GOLPO_QJS_HOST_NOTIFY);
          expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
          sb.setBudget(const Duration(minutes: 1));
          final heavyBody = memory
              ? "var a = []; for (;;) a.push('x'.repeat(1 << 20) + a.length);"
              : 'A.sort();';
          expect(
            sb
                .eval(
                  'var A = [], n = 0; A.length = 4294967295; A[7] = 1;'
                  'function heavy() { $heavyBody }'
                  'function f() { $js n++; host.log.info("after"); }'
                  '0;',
                  strict: false,
                )
                .code,
            GOLPO_QJS_OK,
          );
          // Filling the heap takes longer than the budget of the other half.
          sb.setBudget(
            memory
                ? const Duration(seconds: 20)
                : const Duration(milliseconds: 100),
          );
          final r = sb.call('f');
          expect(
            r.code,
            memory ? GOLPO_QJS_E_MEMORY : GOLPO_QJS_E_CPU_BUDGET,
            reason: '$r',
          );
          if (!memory) {
            expect(
              sb.cpuUsed,
              lessThan(const Duration(milliseconds: 100) + _bound),
            );
          }
          expect(sb.nextHostRequest(), isNull);
        });
      }
    }
  });

  test('the patch is applied to the vendored sources', () {
    final r = Process.runSync('bash', [
      'tools/quickjs/check-patches.sh',
    ], workingDirectory: _packageDir.parent.parent.path);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });
}
