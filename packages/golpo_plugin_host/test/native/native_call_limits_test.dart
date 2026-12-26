/// The CPU budget and the cancel flag hold during a loop of heavy native
/// calls (task 1.26 of add-plugin-runtime, the finding of PLG-215).
///
/// The interpreter polls the budget and the cancel flag every few thousand
/// instructions, which says nothing about the time one native call takes: a
/// loop whose every iteration is one heavy call ran 300 iterations, 1.5 s of
/// CPU, under a 30 ms budget. The shim now checks both on entry to and on
/// exit from every native function a plugin can call, in one place
/// (`guarded_native` in `native/golpo_qjs.c`). One budget test and one cancel
/// test per family: notify members (the `log` family), async members (every
/// other host service) and the `PluginError` constructor.
///
/// Time is measured as the sandbox's own CPU time, never wall time, with
/// bounds several times above what the fixed code needs and far below what
/// the unfixed code used, so the tests hold on a loaded machine.
@Timeout(Duration(seconds: 30))
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

const _budget = Duration(milliseconds: 30);

/// Far above one call after the budget ran out (about 5 ms), far below the
/// 1.5 s the pinned finding measured.
const _bound = Duration(milliseconds: 500);

/// One iteration costs about 5 ms of engine work in `repeat` (a 2 MiB
/// string), so the loop would take over a second without the guard.
const _heavy = "'x'.repeat(2097150)";

/// One family: the JS of one loop iteration that ends in a call of a member
/// of that family.
const _families = <String, String>{
  'a notify member (log.info)': 'host.log.info({}, $_heavy);',
  'an async member (net.get)': 'host.net.get($_heavy).catch(function () {});',
  'the PluginError constructor': "new host.PluginError('c', $_heavy);",
};

QuickJsSandbox _sandbox({Pointer<Int32>? cancelFlag, Duration? budget}) {
  final sb = QuickJsSandbox.create(
    memoryLimit: 64 << 20,
    maxStackSize: 256 << 10,
    cancelFlag: cancelFlag,
    cpuBudget: budget ?? _budget,
  );
  addTearDown(sb.free);
  sb.defineHost('log.info', GOLPO_QJS_HOST_NOTIFY);
  sb.defineHost('net.get', GOLPO_QJS_HOST_ASYNC);
  expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
  return sb;
}

/// Defines `f`, which runs [iteration] [n] times.
void _define(QuickJsSandbox sb, String iteration, {int n = 300}) {
  sb.setBudget(_budget);
  expect(
    sb
        .eval('function f() { for (var i = 0; i < $n; i++) { $iteration } }')
        .code,
    GOLPO_QJS_OK,
  );
}

Future<void> _cancelFromAnotherIsolate(int address, int delayMs) =>
    Isolate.run(() {
      sleep(Duration(milliseconds: delayMs));
      golpo_qjs_flag_store(Pointer<Int32>.fromAddress(address), 1);
    });

void main() {
  group('CPU budget during a loop of native calls', () {
    for (final MapEntry(key: family, value: iteration) in _families.entries) {
      test('$family stops at the budget', () {
        final sb = _sandbox();
        _define(sb, iteration);
        sb.setBudget(_budget);
        final r = sb.call('f');
        expect(r.code, GOLPO_QJS_E_CPU_BUDGET, reason: '$r');
        expect(sb.fault, GOLPO_QJS_E_CPU_BUDGET);
        expect(
          sb.cpuUsed,
          lessThan(_bound),
          reason: 'ran ${sb.cpuUsed} under a $_budget budget',
        );
      });
    }

    test('one call with a large argument stays within one call of the '
        'budget', () {
      // A 2 MiB string of control characters is the most the serializer
      // can be made to escape (about 6 ms): no loop of heavy builtins, only
      // the calls themselves.
      final sb = _sandbox();
      sb.setBudget(const Duration(seconds: 5));
      expect(
        sb
            .eval(
              "var S = '\\n'.repeat(350000);"
              'function g() { for (var i = 0; i < 3000; i++) '
              '{ host.net.get(S).catch(function () {}); } }',
            )
            .code,
        GOLPO_QJS_OK,
      );
      sb.setBudget(_budget);
      final r = sb.call('g');
      expect(r.code, GOLPO_QJS_E_CPU_BUDGET, reason: '$r');
      expect(sb.cpuUsed, lessThan(_bound));
    });

    test('the fault cannot be caught: no catch or finally block runs', () {
      final sb = _sandbox();
      sb.setBudget(const Duration(seconds: 5));
      // The loop spends the budget in a builtin the interpreter does not
      // poll in; the host call then raises the fault. If the plugin could
      // catch it, the catch block would burn a second.
      expect(
        sb
            .eval(
              'function f() { for (var i = 0; i < 20; i++) $_heavy;'
              ' try { host.log.info(1); }'
              ' catch (e) { for (var k = 0; k < 200; k++) $_heavy; }'
              ' finally { for (var k = 0; k < 200; k++) $_heavy; } }',
            )
            .code,
        GOLPO_QJS_OK,
      );
      sb.setBudget(_budget);
      final r = sb.call('f');
      expect(r.code, GOLPO_QJS_E_CPU_BUDGET, reason: '$r');
      expect(sb.cpuUsed, lessThan(_bound));
    });

    test('a fault a promise executor swallowed still stops the next host '
        'call', () {
      // A builtin that turns exceptions into rejections ends the unwinding
      // at the executor; the fault is sticky, so the very next host call
      // (here the first of a heavy loop) is refused again and ends the call.
      final sb = _sandbox();
      sb.setBudget(const Duration(seconds: 5));
      expect(
        sb
            .eval(
              'function f() { for (var i = 0; i < 20; i++) $_heavy;'
              ' new Promise(function () { host.log.info(1); });'
              ' for (var k = 0; k < 200; k++) host.log.info($_heavy); }',
            )
            .code,
        GOLPO_QJS_OK,
      );
      sb.setBudget(_budget);
      final r = sb.call('f');
      expect(r.code, GOLPO_QJS_E_CPU_BUDGET, reason: '$r');
      expect(sb.cpuUsed, lessThan(_bound));
    });
  });

  group('cancellation during a loop of native calls', () {
    for (final MapEntry(key: family, value: iteration) in _families.entries) {
      test('$family stops when the host cancels', () async {
        final flag = calloc<Int32>();
        addTearDown(() => calloc.free(flag));
        final sb = _sandbox(
          cancelFlag: flag,
          budget: const Duration(minutes: 5),
        );
        sb.setBudget(const Duration(seconds: 5));
        expect(
          sb.eval('function f() { for (;;) { $iteration } }').code,
          GOLPO_QJS_OK,
        );
        sb.setBudget(const Duration(minutes: 5));
        final canceller = _cancelFromAnotherIsolate(flag.address, 100);
        final r = sb.call('f');
        await canceller;
        expect(r.code, GOLPO_QJS_E_CANCELLED, reason: '$r');
        expect(sb.fault, GOLPO_QJS_E_CANCELLED);
        // The loop spent about 100 ms of wall time before the flag was set
        // (a CPU second at most, however late the other isolate started).
        expect(sb.cpuUsed, lessThan(const Duration(seconds: 2)));
      });
    }

    test('a flag that is already set stops the first host call', () {
      final flag = calloc<Int32>();
      addTearDown(() => calloc.free(flag));
      final sb = _sandbox(cancelFlag: flag, budget: const Duration(minutes: 5));
      sb.setBudget(const Duration(seconds: 5));
      expect(
        sb.eval('function f() { host.log.info(1); return 1; }').code,
        GOLPO_QJS_OK,
      );
      golpo_qjs_flag_store(flag, 1);
      expect(sb.call('f').code, GOLPO_QJS_E_CANCELLED);
    });
  });
}
