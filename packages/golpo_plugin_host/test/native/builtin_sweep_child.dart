/// The child process of `builtin_sweep_test.dart`: runs the cases of
/// `builtin_sweep_cases.dart` named in a file (one name per line) and prints
/// one line per case. A `START` line comes before each case, so the parent
/// knows which one hangs and can kill this process: nothing inside it could
/// stop an engine call that never polls.
///
/// Usage: `builtin_sweep_child.dart <mode> [names-file]`, with the modes
///
/// * `quick`: a 60 ms CPU budget; a call that ends sooner runs again with half
///   of its time;
/// * `shipped`: the shipped budget, once;
/// * `cancel`: the shipped budget, and another isolate cancels after 40 ms;
/// * `full`: the shipped budget, then eight fractions of the time that run
///   took, so that a part of the call that is not polled is found wherever
///   it lies. This is the mode to use after an engine upgrade (minutes);
/// * `heaps`: not the cases, but two programs that crashed an engine whose
///   error paths were not ready for polls, over a range of heap limits;
/// * `list`: prints the names.
///
/// The heap and stack limits are the shipped ones in every mode. The columns
/// of a `RESULT` line are the name, the result code of the first run, its CPU
/// time, the worst overshoot past a budget (or past the cancellation), the
/// codes of the later runs and the error text; times in microseconds.
library;

import 'dart:developer';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/policy.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';

import 'builtin_sweep_cases.dart';

const _fullFractions = [0.02, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 0.95];
const _quickBudget = Duration(milliseconds: 60);
const _cancelAfter = Duration(milliseconds: 40);

typedef _Run = ({int code, int usedUs, String text});

/// Prepares [c] under a roomy budget and calls it under [budgetUs]. [armed]
/// runs right before the call.
_Run _run(
  SweepCase c,
  int budgetUs, {
  Pointer<Int32>? cancelFlag,
  void Function()? armed,
}) {
  final sb = QuickJsSandbox.create(cancelFlag: cancelFlag);
  try {
    sb.setBudget(const Duration(minutes: 5));
    final e = sb.eval(c.source, strict: false);
    if (e.code != GOLPO_QJS_OK) {
      return (code: -1, usedUs: 0, text: 'setup: ${e.code} ${e.message}');
    }
    sb.setBudget(Duration(microseconds: budgetUs));
    armed?.call();
    final r = sb.call('f');
    final text = r.message.replaceAll('\n', ' ');
    return (
      code: r.code,
      usedUs: sb.cpuUsed.inMicroseconds,
      text: '${r.name} ${text.substring(0, min(60, text.length))}',
    );
  } finally {
    sb.free();
  }
}

void _print(SweepCase c, _Run first, int worstUs, Iterable<int> codes) =>
    stdout.writeln(
      'RESULT\t${c.name}\t${first.code}\t${first.usedUs}\t$worstUs\t'
      '${codes.join(',')}\t${first.text}',
    );

void _budgets(
  SweepCase c,
  Duration budget, {
  List<double> fractions = const [],
}) {
  final limit = budget.inMicroseconds;
  final first = _run(c, limit);
  var worst = max(0, first.usedUs - limit);
  final codes = <int>{};
  if (first.code >= 0) {
    for (final f in fractions) {
      final part = max(1000, (min(first.usedUs, limit) * f).round());
      if (part >= first.usedUs) continue;
      if (first.usedUs > limit && fractions.length == 1) continue;
      final r = _run(c, part);
      codes.add(r.code);
      worst = max(worst, r.usedUs - part);
    }
  }
  _print(c, first, worst, codes);
}

/// The other thread: once armed, sets the cancel flag at `flagAddress` after
/// [_cancelAfter] and stores how much wall time had passed since the call
/// began. That is at least the CPU time the call had used by then, so the
/// overshoot computed from it is CPU time and never comes out too large on a
/// loaded machine.
void _canceller((SendPort, int, int) args) {
  final (ready, goAddress, flagAddress) = args;
  final go = Pointer<Int64>.fromAddress(goAddress);
  final flag = Pointer<Int32>.fromAddress(flagAddress);
  ready.send(null);
  while (go.value != _ended) {
    if (go.value == _armed) {
      sleep(_cancelAfter);
      golpo_qjs_flag_store(flag, 1);
      (go + 2).value = Timeline.now - (go + 1).value;
      go.value = _cancelled;
    }
    sleep(const Duration(milliseconds: 1));
  }
}

const _idle = 0, _armed = 1, _cancelled = 2, _ended = 3;

Future<void> _cancels(Iterable<SweepCase> cases) async {
  // The state, the clock when the call began, the time until the flag.
  final go = calloc<Int64>(3);
  final flag = calloc<Int32>();
  final ready = ReceivePort();
  await Isolate.spawn(_canceller, (ready.sendPort, go.address, flag.address));
  await ready.first;
  for (final c in cases) {
    stdout.writeln('START\t${c.name}');
    go.value = _idle;
    golpo_qjs_flag_store(flag, 0);
    final r = _run(
      c,
      pluginCpuBudget.inMicroseconds,
      cancelFlag: flag,
      armed: () {
        (go + 1).value = Timeline.now;
        go.value = _armed;
      },
    );
    while (go.value == _armed) {
      sleep(const Duration(milliseconds: 1));
    }
    _print(c, r, max(0, r.usedUs - (go + 2).value), const []);
  }
  go.value = _ended;
}

/// The heap is full when the fault is raised, so even its error object cannot
/// be built: an async function that never ends keeps every promise alive.
const _fullHeap = [
  'var f = async function g() { await null; return g(); }; f(); 0;',
  'var a = []; (async function g() { for (;;) { '
      'a.push(JSON.stringify([[a.length]], null, 10)); await null; } })(); 0;',
];

void _heaps() {
  for (final (i, js) in _fullHeap.indexed) {
    for (var kib = 1536; kib <= 12288; kib += 512) {
      final name = 'full heap $i, $kib KiB';
      stdout.writeln('START\t$name');
      final sb = QuickJsSandbox.create(
        memoryLimit: kib << 10,
        cpuBudget: const Duration(minutes: 5),
      );
      var r = sb.eval(js);
      while (r.code == GOLPO_QJS_OK) {
        r = sb.runJobs(1 << 30).$1;
      }
      final used = sb.cpuUsed.inMicroseconds;
      stdout.writeln('RESULT\t$name\t${r.code}\t$used\t0\t\t${r.name}');
      sb.free();
    }
  }
}

Future<void> main(List<String> args) async {
  final mode = args.first;
  if (mode == 'list') {
    sweepCases.map((c) => c.name).forEach(stdout.writeln);
    return;
  }
  if (mode == 'heaps') {
    _heaps();
    stdout.writeln('DONE');
    return;
  }
  final names = args.length < 2
      ? null
      : File(args[1]).readAsLinesSync().where((l) => l.isNotEmpty).toSet();
  final cases = sweepCases.where((c) => names?.contains(c.name) ?? true);
  if (mode == 'cancel') {
    await _cancels(cases);
  } else {
    for (final c in cases) {
      stdout.writeln('START\t${c.name}');
      switch (mode) {
        case 'full':
          _budgets(c, pluginCpuBudget, fractions: _fullFractions);
        case 'shipped':
          _budgets(c, pluginCpuBudget);
        case 'quick':
          _budgets(c, _quickBudget, fractions: const [0.5]);
        default:
          throw ArgumentError.value(mode, 'mode');
      }
    }
  }
  stdout.writeln('DONE');
}
