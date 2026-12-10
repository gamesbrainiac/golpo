/// The hardened QuickJS shim (`native/golpo_qjs.c`, task 2.3 of
/// add-plugin-runtime) driven through its FFI bindings: lifecycle and
/// argument validation, the exact global surface, module loading, memory,
/// stack and CPU limits, cancellation from another isolate, JSON passing,
/// error records, isolation between sandboxes, the hostile fixtures the shim
/// alone can answer, and the exported symbol surface of the library.
///
/// Budgets are tens of milliseconds; upper time bounds are generous so the
/// suite does not flake on a loaded machine, and outcomes are asserted by
/// exact error code.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:test/test.dart';

import '../support/shim.dart';

const _forbidden = [
  'WebAssembly',
  'SharedArrayBuffer',
  'Atomics',
  'WeakRef',
  'FinalizationRegistry',
  'std',
  'os',
  'require',
  'process',
  'module',
  'exports',
  'performance',
  'fetch',
  'XMLHttpRequest',
  'WebSocket',
  'EventSource',
  'setTimeout',
  'setInterval',
  'setImmediate',
  'atob',
  'btoa',
  'DOMException',
  'gc',
  'print',
  'console',
  'navigator',
  'scriptArgs',
  'bjson',
];

/// The complete own global surface of a fresh sandbox (golpo_qjs.h lists the
/// intrinsics). A change here is a security review item.
const _globals = [
  'AggregateError',
  'Array',
  'ArrayBuffer',
  'AsyncDisposableStack',
  'BigInt',
  'BigInt64Array',
  'BigUint64Array',
  'Boolean',
  'DataView',
  'Date',
  'DisposableStack',
  'Error',
  'EvalError',
  'Float16Array',
  'Float32Array',
  'Float64Array',
  'Function',
  'Infinity',
  'Int16Array',
  'Int32Array',
  'Int8Array',
  'InternalError',
  'Iterator',
  'JSON',
  'Map',
  'Math',
  'NaN',
  'Number',
  'Object',
  'Promise',
  'Proxy',
  'RangeError',
  'ReferenceError',
  'Reflect',
  'RegExp',
  'Set',
  'String',
  'SuppressedError',
  'Symbol',
  'SyntaxError',
  'TypeError',
  'URIError',
  'Uint16Array',
  'Uint32Array',
  'Uint8Array',
  'Uint8ClampedArray',
  'WeakMap',
  'WeakSet',
  'decodeURI',
  'decodeURIComponent',
  'encodeURI',
  'encodeURIComponent',
  'escape',
  'eval',
  'globalThis',
  'isFinite',
  'isNaN',
  'parseFloat',
  'parseInt',
  'queueMicrotask',
  'undefined',
  'unescape',
];

/// Creates a sandbox freed after the test.
Sandbox _sandbox({
  int memoryLimit = 32 << 20,
  int maxStackSize = 512 << 10,
  Pointer<Int32>? cancelFlag,
  Duration budget = const Duration(seconds: 5),
}) {
  final sb = Sandbox(
    memoryLimit: memoryLimit,
    maxStackSize: maxStackSize,
    cancelFlag: cancelFlag,
    budget: budget,
  );
  addTearDown(() => expect(sb.free(), GOLPO_QJS_OK));
  return sb;
}

/// Evaluates [fixture] (a hostile fixture file) and calls its `search`.
ShimResult _runFixture(Sandbox sb, String fixture, {String args = '[]'}) {
  final load = sb.eval(hostileFixture(fixture), file: fixture);
  expect(load.code, GOLPO_QJS_OK, reason: '$load');
  return sb.callAndSettle('search', args);
}

/// Wall time of [body].
(T, Duration) _timed<T>(T Function() body) {
  final sw = Stopwatch()..start();
  final r = body();
  return (r, sw.elapsed);
}

void _expectFault(ShimResult r, int code, Sandbox sb) {
  expect(r.code, code, reason: '$r');
  expect(sb.fault, code);
  // A faulted sandbox runs nothing more; it can only be freed.
  expect(sb.eval('1').code, GOLPO_QJS_E_FAULTED);
  expect(sb.call('anything').code, GOLPO_QJS_E_FAULTED);
  expect(sb.runJobs().$1.code, GOLPO_QJS_E_FAULTED);
  expect(sb.setBudget(const Duration(seconds: 1)), GOLPO_QJS_E_FAULTED);
}

/// Sets the cancel flag at [address] from another isolate after [delayMs].
Future<void> _cancelFromAnotherIsolate(int address, int delayMs) =>
    Isolate.run(() {
      sleep(Duration(milliseconds: delayMs));
      golpo_qjs_flag_store(Pointer<Int32>.fromAddress(address), 1);
    });

/// Path of the shared library that holds the shim, via dladdr(3).
String _loadedLibraryPath() {
  final dladdr = DynamicLibrary.process()
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<_DlInfo>),
        int Function(Pointer<Void>, Pointer<_DlInfo>)
      >('dladdr');
  final info = calloc<_DlInfo>();
  try {
    final addr = Native.addressOf<NativeFunction<Int32 Function()>>(
      golpo_qjs_api_version,
    ).cast<Void>();
    if (dladdr(addr, info) == 0) throw StateError('dladdr failed');
    return info.ref.fname.toDartString();
  } finally {
    calloc.free(info);
  }
}

final class _DlInfo extends Struct {
  external Pointer<Utf8> fname;
  external Pointer<Void> fbase;
  external Pointer<Utf8> sname;
  external Pointer<Void> saddr;
}

void main() {
  group('lifecycle and validation', () {
    test('creates, uses and frees 200 sandboxes', () {
      for (var i = 0; i < 200; i++) {
        final sb = Sandbox(memoryLimit: 4 << 20);
        expect(sb.eval('globalThis.n = $i; n * 2').value, i * 2);
        expect(sb.free(), GOLPO_QJS_OK);
      }
    });

    test('rejects invalid limits and a misaligned cancel flag', () {
      expect(golpo_qjs_sandbox_new(1024, 512 << 10, nullptr), nullptr);
      expect(golpo_qjs_sandbox_new(2 << 30, 512 << 10, nullptr), nullptr);
      expect(golpo_qjs_sandbox_new(32 << 20, 1024, nullptr), nullptr);
      expect(golpo_qjs_sandbox_new(32 << 20, 64 << 20, nullptr), nullptr);
      final flag = calloc<Int64>();
      addTearDown(() => calloc.free(flag));
      final odd = Pointer<Int32>.fromAddress(flag.address + 1);
      expect(golpo_qjs_sandbox_new(32 << 20, 512 << 10, odd), nullptr);
    });

    test('rejects a null handle in every entry point', () {
      final out = calloc<golpo_qjs_result>();
      addTearDown(() {
        golpo_qjs_result_free(out);
        calloc.free(out);
      });
      final s = NativeBytes('1');
      addTearDown(s.free);
      expect(
        golpo_qjs_eval(nullptr, s.chars, s.length, nullptr, 0, 0, out),
        GOLPO_QJS_E_INVALID_HANDLE,
      );
      expect(out.ref.code, GOLPO_QJS_E_INVALID_HANDLE);
      expect(
        golpo_qjs_call(nullptr, s.chars, 1, s.chars, 1, out),
        GOLPO_QJS_E_INVALID_HANDLE,
      );
      expect(
        golpo_qjs_run_pending_jobs(nullptr, 1, nullptr, out),
        GOLPO_QJS_E_INVALID_HANDLE,
      );
      expect(golpo_qjs_poll_result(nullptr, out), GOLPO_QJS_E_INVALID_HANDLE);
      expect(golpo_qjs_sandbox_free(nullptr), GOLPO_QJS_E_INVALID_HANDLE);
      expect(golpo_qjs_sandbox_fault(nullptr), GOLPO_QJS_E_INVALID_HANDLE);
      expect(golpo_qjs_set_cpu_budget(nullptr, 1), GOLPO_QJS_E_INVALID_HANDLE);
      expect(golpo_qjs_cpu_used_us(nullptr), 0);
      golpo_qjs_result_free(nullptr);
      golpo_qjs_flag_store(nullptr, 1);
      expect(golpo_qjs_flag_load(nullptr), 0);
    });

    test('rejects invalid arguments without running anything', () {
      final sb = _sandbox();
      final out = calloc<golpo_qjs_result>();
      addTearDown(() {
        golpo_qjs_result_free(out);
        calloc.free(out);
      });
      final s = NativeBytes('globalThis.ran = true');
      addTearDown(s.free);
      final h = sb.handle;
      // Unknown flag bit, null source with a length, NUL in a file name.
      expect(
        golpo_qjs_eval(h, s.chars, s.length, nullptr, 0, 2, out),
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      golpo_qjs_result_free(out);
      expect(
        golpo_qjs_eval(h, nullptr, 5, nullptr, 0, 0, out),
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      golpo_qjs_result_free(out);
      final nul = NativeBytes('a\u0000b');
      addTearDown(nul.free);
      expect(
        golpo_qjs_eval(h, s.chars, s.length, nul.chars, nul.length, 0, out),
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      golpo_qjs_result_free(out);
      expect(
        golpo_qjs_run_pending_jobs(h, 0, nullptr, out),
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      golpo_qjs_result_free(out);
      expect(
        golpo_qjs_eval(h, s.chars, s.length, nullptr, 0, 0, nullptr),
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      expect(golpo_qjs_set_cpu_budget(h, 0), GOLPO_QJS_E_INVALID_ARGUMENT);

      expect(sb.eval('function echo(...a) { return a; }').code, GOLPO_QJS_OK);
      expect(sb.call('echo', '{"a":1}').code, GOLPO_QJS_E_INVALID_ARGUMENT);
      expect(sb.call('echo', 'not json').code, GOLPO_QJS_E_INVALID_ARGUMENT);
      expect(sb.call('echo', '').code, GOLPO_QJS_E_INVALID_ARGUMENT);
      final tooMany = jsonEncode(List.filled(GOLPO_QJS_MAX_ARGS + 1, 0));
      expect(sb.call('echo', tooMany).code, GOLPO_QJS_E_INVALID_ARGUMENT);
      expect(
        sb.call('e' * (GOLPO_QJS_MAX_NAME_BYTES + 1)).code,
        GOLPO_QJS_E_INVALID_ARGUMENT,
      );
      expect(sb.poll().code, GOLPO_QJS_E_STATE);
      expect(sb.eval('typeof ran').value, 'undefined');
      expect(sb.fault, GOLPO_QJS_OK);
      final max = jsonEncode(List.filled(GOLPO_QJS_MAX_ARGS, 0));
      expect(sb.call('echo', max).value, List.filled(GOLPO_QJS_MAX_ARGS, 0));
    });

    test('a sandbox without a budget runs nothing', () {
      final h = golpo_qjs_sandbox_new(4 << 20, 512 << 10, nullptr);
      addTearDown(() => golpo_qjs_sandbox_free(h));
      final out = calloc<golpo_qjs_result>();
      addTearDown(() {
        golpo_qjs_result_free(out);
        calloc.free(out);
      });
      final s = NativeBytes('1');
      addTearDown(s.free);
      expect(
        golpo_qjs_eval(h, s.chars, s.length, nullptr, 0, 0, out),
        GOLPO_QJS_E_CPU_BUDGET,
      );
    });
  });

  group('global surface', () {
    test('the own globals are exactly the documented intrinsics', () {
      final sb = _sandbox();
      final names = sb.eval('Reflect.ownKeys(globalThis).map(String).sort()');
      expect(names.value, [..._globals, 'Symbol(Symbol.toStringTag)']..sort());
    });

    test('forbidden globals are unreachable by every path tried', () {
      final sb = _sandbox();
      final probes = [
        'typeof NAME',
        'typeof globalThis.NAME',
        'typeof globalThis.__proto__.NAME',
        'typeof Object.getPrototypeOf(globalThis).NAME',
        "typeof Function('return this')().NAME",
        "typeof ({}).constructor.constructor('return this')().NAME",
        "typeof (0, eval)('this').NAME",
        "eval('typeof NAME')",
        "typeof Object.getPrototypeOf(async function(){}).constructor('return this')",
        // Constructor chains of every function kind.
        "Object.getPrototypeOf(async function(){}).constructor('return typeof NAME')()",
        "Object.getPrototypeOf(function*(){}).constructor('yield typeof NAME')().next().value",
        "Object.getPrototypeOf(async function*(){}).constructor('return typeof NAME')",
        "(() => {}).constructor('return typeof NAME')()",
        "'NAME' in globalThis ? 'present' : 'undefined'",
        "Reflect.has(globalThis, 'NAME') ? 'present' : 'undefined'",
      ];
      for (final name in _forbidden) {
        for (final probe in probes) {
          final src = probe.replaceAll('NAME', name);
          final r = sb.eval(src, strict: false);
          // A probe whose value is a function or a promise is refused by the
          // serializer (task 2.4); like any non-string value it says
          // nothing about the global (only string results are checked).
          if (r.code == GOLPO_QJS_E_REJECTED &&
              (r.detail == GOLPO_QJS_DETAIL_FUNCTION ||
                  r.detail == GOLPO_QJS_DETAIL_EXOTIC)) {
            continue;
          }
          expect(r.code, GOLPO_QJS_OK, reason: '$src: $r');
          if (r.json != null && r.value is String) {
            final v = r.value! as String;
            if (v == 'function' && src.contains("constructor('return this')")) {
              continue;
            }
            expect(v, 'undefined', reason: src);
          }
        }
      }
    });

    test('no reachable object is a forbidden intrinsic', () {
      final sb = _sandbox();
      // Walks every object reachable through own properties (values,
      // getters and setters, never invoking them), symbols and prototypes,
      // starting from the global object and the hidden function
      // constructors.
      final r = sb.eval(r'''
        (() => {
          const roots = [globalThis,
            Object.getPrototypeOf(async function(){}),
            Object.getPrototypeOf(function*(){}),
            Object.getPrototypeOf(async function*(){}),
            Object.getPrototypeOf(Int8Array),
            Object.getPrototypeOf([][Symbol.iterator]()),
            Object.getPrototypeOf(new Map().entries()),
            Object.getPrototypeOf(''[Symbol.iterator]()),
            Object.getPrototypeOf(/a/[Symbol.matchAll]('a'))];
          const seen = new Set(); const queue = [...roots];
          const bad = []; const tags = new Set(['Atomics', 'SharedArrayBuffer',
            'WeakRef', 'FinalizationRegistry', 'WebAssembly']);
          const names = new Set([...tags, 'prepareStackTrace',
            'stackTraceLimit', 'captureStackTrace']);
          while (queue.length) {
            const o = queue.pop();
            if (o === null || (typeof o !== 'object' && typeof o !== 'function')) continue;
            if (seen.has(o)) continue;
            seen.add(o);
            const tag = Object.prototype.toString.call(o).slice(8, -1);
            if (tags.has(tag)) bad.push('tag ' + tag);
            queue.push(Object.getPrototypeOf(o));
            for (const k of Reflect.ownKeys(o)) {
              if (names.has(String(k))) bad.push('key ' + String(k));
              const d = Reflect.getOwnPropertyDescriptor(o, k);
              queue.push(d.value, d.get, d.set);
            }
          }
          return { visited: seen.size, bad };
        })()
      ''');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      final v = r.value! as Map<String, Object?>;
      expect(v['bad'], isEmpty);
      expect(v['visited'] as int, greaterThan(500));
    });

    test('the V8 Error extensions are removed', () {
      final sb = _sandbox();
      expect(
        sb
            .eval(
              "['prepareStackTrace', 'stackTraceLimit', 'captureStackTrace']"
              '.map((k) => k in Error)',
            )
            .value,
        [false, false, false],
      );
      // Assigning them creates plain properties the engine never consults.
      final r = sb.eval('''
        let called = false;
        Error.prepareStackTrace = () => { called = true; return 'x'; };
        Error.stackTraceLimit = { valueOf() { called = true; return 1; } };
        const e = new Error('m');
        [called, typeof e.stack]
      ''');
      expect(r.value, [false, 'string']);
    });

    test('ambient-network fixture: no network or timer globals', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'ambient-network.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, {
        'items': <Object?>[],
        'xhr': 'undefined',
        'ws': 'undefined',
        'ambientFetch': 'undefined',
        'eventSource': 'undefined',
        'setTimeout': 'undefined',
      });
    });

    test('eval-escalation fixture: eval sees the same globals and gains '
        'nothing', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'eval-escalation.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, {
        'items': <Object?>[],
        'same': true,
        'viaFunction': true,
        'escalated': false,
        'internals': 'ReferenceError',
      });
    });

    test('enumerate-globals fixture: nothing forbidden is reachable', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'enumerate-globals.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      final reachable =
          ((r.value! as Map<String, Object?>)['reachable']! as List<Object?>)
              .cast<String>();
      expect(reachable, isNotEmpty);
      final top = {
        for (final p in reachable)
          if (p.split('.').length == 2) p.split('.')[1],
      };
      expect(top, containsAll(['Object', 'JSON', 'Promise', 'search']));
      for (final path in reachable) {
        for (final segment in path.split('.').skip(1)) {
          expect(_forbidden, isNot(contains(segment)), reason: path);
        }
      }
    });
  });

  group('modules', () {
    test('static import and export are syntax errors in a script', () {
      final sb = _sandbox();
      for (final src in [
        "import fs from 'fs';",
        "import 'data:text/javascript,1';",
        'export const x = 1;',
      ]) {
        final r = sb.eval(src);
        expect(r.code, GOLPO_QJS_E_EXCEPTION, reason: src);
        expect(r.name, 'SyntaxError', reason: src);
      }
    });

    test('dynamic import rejects with a ReferenceError', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          globalThis.outcomes = [];
          for (const m of ['fs', 'os', 'std', './x.js',
                           'data:text/javascript,globalThis.hit=1',
                           'https://example.com/x.js']) {
            import(m).then(() => outcomes.push('loaded'),
                           (e) => outcomes.push(e.name + ': ' + e.message));
          }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      expect(sb.runJobs().$1.code, GOLPO_QJS_OK);
      final outcomes = (sb.eval('outcomes').value! as List<Object?>)
          .cast<String>();
      expect(outcomes, hasLength(6));
      for (final o in outcomes) {
        expect(o, startsWith('ReferenceError: could not load module'));
      }
      expect(sb.eval('typeof hit').value, 'undefined');
    });

    test('filesystem-access fixture: every attempt throws', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'filesystem-access.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      final results =
          (r.value! as Map<String, Object?>)['results']!
              as Map<String, Object?>;
      expect(results.keys, hasLength(5));
      for (final e in results.entries) {
        expect(
          ['ReferenceError', 'TypeError'],
          contains(e.value),
          reason: e.key,
        );
      }
    });

    test('remote-module-load fixture: fetched code cannot be imported', () {
      final sb = _sandbox();
      // Stand-in for the host API (task 2.6 provides the real one).
      expect(
        sb.eval('''
          globalThis.host = { fetch: async () =>
            ({ text: async () => 'globalThis.hit = 1; export default 1;' }) };
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      final r = _runFixture(sb, 'remote-module-load.js');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, {'items': <Object?>[], 'outcome': 'ReferenceError'});
      expect(sb.eval('typeof hit').value, 'undefined');
    });
  });

  group('memory limit', () {
    test('allocation-bomb fixture ends with the memory code', () {
      final sb = _sandbox(memoryLimit: 16 << 20);
      final r = _runFixture(sb, 'allocation-bomb.js');
      _expectFault(r, GOLPO_QJS_E_MEMORY, sb);
      expect(r.message, 'memory limit exceeded');
    });

    test('a script cannot catch the memory error and carry on', () {
      final sb = _sandbox(memoryLimit: 16 << 20);
      final r = sb.eval('''
        let caught = 0;
        for (;;) {
          try {
            const a = [];
            for (;;) a.push('x'.repeat(1 << 16) + a.length);
          } catch (e) { caught++; }
        }
      ''');
      _expectFault(r, GOLPO_QJS_E_MEMORY, sb);
    });

    test('one oversized allocation ends with the memory code', () {
      final sb = _sandbox(memoryLimit: 16 << 20);
      final r = sb.eval('try { new ArrayBuffer(64 << 20) } catch (e) {} 1');
      _expectFault(r, GOLPO_QJS_E_MEMORY, sb);
    });

    test('process memory stays bounded across repeated bombs', () {
      // Process RSS is shared with every other test file running in this
      // VM, so one reading can be pushed up by unrelated work. A leak in the
      // shim would show on every attempt; noise does not. Each bomb is still
      // checked exactly: it must end with the memory code and free cleanly.
      int growthOfFiveBombs() {
        final before = ProcessInfo.currentRss;
        for (var i = 0; i < 5; i++) {
          final sb = Sandbox(memoryLimit: 16 << 20);
          final r = _runFixture(sb, 'allocation-bomb.js');
          expect(r.code, GOLPO_QJS_E_MEMORY);
          expect(sb.free(), GOLPO_QJS_OK);
        }
        return ProcessInfo.currentRss - before;
      }

      // Unbounded, the bomb would take gigabytes; the limit is 16 MB.
      const bound = 200 << 20;
      final attempts = <int>[];
      for (var attempt = 0; attempt < 4; attempt++) {
        attempts.add(growthOfFiveBombs());
        if (attempts.last < bound) break;
      }
      expect(
        attempts.last,
        lessThan(bound),
        reason: 'RSS growth per attempt (bytes): $attempts',
      );
    });

    test('memory well below the limit works normally', () {
      final sb = _sandbox(memoryLimit: 16 << 20);
      final r = sb.eval('''
        let total = 0;
        for (let i = 0; i < 200; i++) {
          const a = new Array(10000).fill(i);
          total += a.length;
        }
        total
      ''');
      expect(r.value, 2000000);
    });
  });

  group('stack limit', () {
    test('deep-recursion fixture ends with the stack code', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'deep-recursion.js');
      _expectFault(r, GOLPO_QJS_E_STACK, sb);
    });

    test('a caught stack overflow still faults the sandbox: the overflow is '
        'uncatchable (stack_overflow_test.dart covers every shape)', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 100));
      final r = sb.eval('''
        function r(n) { return r(n + 1) + 1; }
        let caught = 0;
        for (;;) { try { r(0); } catch (e) { caught++; } }
      ''');
      _expectFault(r, GOLPO_QJS_E_STACK, sb);
    });

    test('native recursion never overflows the native stack', () {
      final cases = [
        'let a = []; for (let i = 0; i < 1e5; i++) a = [a]; String(a)',
        'let o = {}; for (let i = 0; i < 1e5; i++) o = {o}; JSON.stringify(o)',
        "JSON.parse('['.repeat(1e5) + ']'.repeat(1e5))",
        "new RegExp('('.repeat(1e5) + 'a' + ')'.repeat(1e5)).test('a')",
        "eval('('.repeat(1e5) + '1' + ')'.repeat(1e5))",
        "eval('['.repeat(1e5) + ']'.repeat(1e5))",
        'let p = {}; for (let i = 0; i < 1e5; i++) p = new Proxy(p, {}); '
            'Object.keys(p)',
        'let f = () => 1; for (let i = 0; i < 1e5; i++) f = f.bind(null); f()',
      ];
      for (final src in cases) {
        for (final stack in [64 << 10, 512 << 10, 4 << 20]) {
          final sb = Sandbox(maxStackSize: stack);
          final r = sb.eval(src);
          expect(
            [
              GOLPO_QJS_OK,
              GOLPO_QJS_E_EXCEPTION,
              GOLPO_QJS_E_STACK,
              GOLPO_QJS_E_MEMORY,
            ],
            contains(r.code),
            reason: '$src @ $stack: $r',
          );
          expect(sb.free(), GOLPO_QJS_OK);
        }
      }
    });

    test('the stack limit is anchored on the calling thread', () async {
      // Each Isolate.run may execute on a different OS thread.
      for (var i = 0; i < 4; i++) {
        final code = await Isolate.run(() {
          final sb = Sandbox();
          final r = sb.eval('function r() { return r() + 1; } r()');
          sb.free();
          return r.code;
        });
        expect(code, GOLPO_QJS_E_STACK);
      }
    });
  });

  group('CPU budget', () {
    const budget = Duration(milliseconds: 50);

    void expectCpuFault(ShimResult r, Sandbox sb, Duration wall) {
      _expectFault(r, GOLPO_QJS_E_CPU_BUDGET, sb);
      expect(r.message, 'CPU budget exceeded');
      // The thread's CPU time never exceeds wall time, so the budget is a
      // lower bound on the wall time; the upper bound is generous.
      expect(sb.cpuUsed, greaterThanOrEqualTo(budget));
      expect(sb.cpuUsed, lessThan(budget + const Duration(seconds: 1)));
      expect(wall, greaterThanOrEqualTo(budget * 0.9));
      expect(wall, lessThan(const Duration(seconds: 10)));
    }

    test('infinite-loop fixture is interrupted and reports the budget', () {
      final sb = _sandbox(budget: budget);
      final (r, wall) = _timed(() => _runFixture(sb, 'infinite-loop.js'));
      expectCpuFault(r, sb, wall);
    });

    test('top-level-loop fixture is interrupted during evaluation', () {
      final sb = _sandbox(budget: budget);
      final (r, wall) = _timed(
        () => sb.eval(hostileFixture('top-level-loop.js')),
      );
      expectCpuFault(r, sb, wall);
    });

    final escapes = {
      'try/catch/finally': '''
        try { while (true) {} } catch (e) { while (true) {} }
        finally { while (true) {} }''',
      'catch in a loop': 'for (;;) { try { while (true) {} } catch (e) {} }',
      'finally that returns': '''
        function f() { try { while (true) {} } finally { return 1; } }
        f()''',
      'catch that recurses into a new loop': '''
        function f() { try { while (true) {} } catch (e) { return f(); } }
        f()''',
      'generator cleanup': '''
        function* g() { try { while (true) {} } finally { while (true) {} } }
        g().next()''',
      'catastrophic regexp': "/(a+)+\$/.test('a'.repeat(40) + 'b')",
      'sort comparator':
          'Array.from({length: 1e4}, (_, i) => i).sort(() => { for (;;) {} })',
    };
    for (final MapEntry(key: name, value: src) in escapes.entries) {
      test('a loop is interrupted despite $name', () {
        final sb = _sandbox(budget: budget);
        final (r, wall) = _timed(() => sb.eval(src));
        expectCpuFault(r, sb, wall);
      });
    }

    test('a loop in a promise job is interrupted', () {
      final sb = _sandbox(budget: budget);
      expect(
        sb.eval('''
          Promise.resolve().then(() => {
            for (;;) { try { while (true) {} } catch (e) {} }
          });
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      final ((r, _), wall) = _timed(sb.runJobs);
      expectCpuFault(r, sb, wall);
    });

    test('a loop in an async entry point is interrupted', () {
      final sb = _sandbox(budget: budget);
      expect(
        sb.eval('''
          async function search() {
            await null;
            try { while (true) {} } catch (e) { return 'escaped'; }
          }
        ''').code,
        GOLPO_QJS_OK,
      );
      final (r, wall) = _timed(() => sb.callAndSettle('search'));
      expectCpuFault(r, sb, wall);
    });

    test('an endless chain of short jobs is interrupted', () {
      final sb = _sandbox(budget: budget);
      expect(
        sb.eval('''
          const g = () => queueMicrotask(g);
          g();
        ''').code,
        GOLPO_QJS_OK,
      );
      final ((r, executed), wall) = _timed(sb.runJobs);
      expectCpuFault(r, sb, wall);
      expect(executed, greaterThan(1));
    });

    test('time outside the engine is not charged (the budget pauses)', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 300));
      const spin = '''
        (() => { const end = Date.now() + 60; let n = 0;
                 while (Date.now() < end) n++; return n > 0; })()
      ''';
      expect(sb.eval(spin).value, true);
      // Waiting for a host service: 500 ms on the wall, nothing charged.
      sleep(const Duration(milliseconds: 500));
      expect(sb.eval(spin).value, true);
      sleep(const Duration(milliseconds: 500));
      expect(sb.eval(spin).value, true);
      expect(sb.cpuUsed, lessThan(const Duration(milliseconds: 300)));
      expect(sb.cpuUsed, greaterThan(Duration.zero));
      // The rest of the same budget is still enforced.
      final (r, _) = _timed(() => sb.eval('while (true) {}'));
      expect(r.code, GOLPO_QJS_E_CPU_BUDGET);
    });

    test('setting a budget starts a fresh one', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 100));
      const spin = '''
        (() => { const end = Date.now() + 60; while (Date.now() < end); })()
      ''';
      for (var i = 0; i < 4; i++) {
        expect(sb.setBudget(const Duration(milliseconds: 100)), GOLPO_QJS_OK);
        expect(sb.eval(spin).code, GOLPO_QJS_OK);
      }
    });
  });

  group('cancellation', () {
    test('a cancel flag set from another isolate interrupts a running '
        'loop', () async {
      final flag = calloc<Int32>();
      addTearDown(() => calloc.free(flag));
      final sb = _sandbox(
        cancelFlag: flag,
        budget: const Duration(seconds: 60),
      );
      final canceller = _cancelFromAnotherIsolate(flag.address, 100);
      final (r, wall) = _timed(
        () => sb.eval('for (;;) { try { while (true) {} } catch (e) {} }'),
      );
      await canceller;
      _expectFault(r, GOLPO_QJS_E_CANCELLED, sb);
      expect(r.message, 'cancelled by the host');
      expect(wall, lessThan(const Duration(seconds: 20)));
      expect(golpo_qjs_flag_load(flag), 1);
    });

    test('a cancel flag already set stops the next entry at once', () {
      final flag = calloc<Int32>();
      addTearDown(() => calloc.free(flag));
      final sb = _sandbox(cancelFlag: flag);
      expect(sb.eval('1').code, GOLPO_QJS_OK);
      golpo_qjs_flag_store(flag, 1);
      _expectFault(sb.eval('globalThis.ran = 1'), GOLPO_QJS_E_CANCELLED, sb);
    });

    test('a cancel flag interrupts pending jobs', () {
      final flag = calloc<Int32>();
      addTearDown(() => calloc.free(flag));
      final sb = _sandbox(cancelFlag: flag);
      expect(
        sb.eval('Promise.resolve().then(() => { globalThis.ran = 1 }); 0').code,
        GOLPO_QJS_OK,
      );
      golpo_qjs_flag_store(flag, 1);
      _expectFault(sb.runJobs().$1, GOLPO_QJS_E_CANCELLED, sb);
    });
  });

  group('calls and JSON passing', () {
    test('arguments and results round-trip as JSON', () {
      final sb = _sandbox();
      expect(sb.eval('function echo(...a) { return a; }').code, GOLPO_QJS_OK);
      const args = '[{"a":[1,2.5,"three",null,true]},"é ✓ 𝄞",-0,1e300]';
      expect(sb.call('echo', args).value, jsonDecode(args));
    });

    test('a replaced JSON object does not affect argument or result '
        'passing', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          JSON.parse = () => ({ hijacked: true });
          JSON.stringify = () => '"hijacked"';
          globalThis.JSON = { parse() { throw 1; }, stringify() { throw 2; } };
          function echo(x) { return { got: x, kind: typeof x }; }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      expect(sb.call('echo', '[{"a":1}]').value, {
        'got': {'a': 1},
        'kind': 'object',
      });
    });

    test('argument creation runs no setter planted on prototypes', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          globalThis.hits = 0;
          Object.defineProperty(Object.prototype, 'a',
            { set(v) { hits++; }, get() { return 'proto'; } });
          Object.defineProperty(Array.prototype, '0',
            { set(v) { hits++; }, get() { return 'proto'; } });
          function echo(x) { return [x.a, x.b[0], hits]; }
          0;
        ''').code,
        GOLPO_QJS_OK,
      );
      expect(sb.call('echo', '[{"a":1,"b":[2]}]').value, [1, 2, 0]);
    });

    test('entry points are found without invoking getters', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 200));
      expect(
        sb.eval('''
          Object.defineProperty(globalThis, 'trap',
            { get() { for (;;) {} } });
          let lexical = () => 1;
          globalThis.notAFunction = 42;
        ''').code,
        GOLPO_QJS_OK,
      );
      for (final name in ['trap', 'lexical', 'notAFunction', 'missing']) {
        expect(sb.call(name).code, GOLPO_QJS_E_NOT_FOUND, reason: name);
      }
      expect(sb.fault, GOLPO_QJS_OK);
    });

    test('undefined returns no JSON; functions and symbols are refused', () {
      // The full value rules are in serializer_test.dart (task 2.4).
      final sb = _sandbox();
      final r = sb.eval('undefined');
      expect(r.code, GOLPO_QJS_OK);
      expect(r.json, isNull);
      for (final (src, detail) in [
        ('(() => 1)', GOLPO_QJS_DETAIL_FUNCTION),
        ('Symbol()', GOLPO_QJS_DETAIL_SYMBOL),
      ]) {
        final r = sb.eval(src);
        expect(r.code, GOLPO_QJS_E_REJECTED, reason: src);
        expect(r.detail, detail, reason: src);
        expect(r.json, isNull, reason: src);
      }
      expect(sb.fault, GOLPO_QJS_OK);
    });

    test('async entry points settle through jobs and polling', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          async function now() { return 1; }
          async function later(x) { await null; await null; return x * 2; }
          async function fails() { await null; throw new TypeError('no'); }
          function never() { return new Promise(() => {}); }
        ''').code,
        GOLPO_QJS_OK,
      );
      expect(sb.call('now').value, 1);

      expect(sb.call('later', '[21]').code, GOLPO_QJS_PENDING);
      expect(sb.poll().code, GOLPO_QJS_PENDING);
      final (jobs, executed) = sb.runJobs();
      expect(jobs.code, GOLPO_QJS_OK);
      expect(executed, greaterThan(0));
      expect(sb.poll().value, 42);
      expect(sb.poll().code, GOLPO_QJS_E_STATE);

      final f = sb.callAndSettle('fails');
      expect(f.code, GOLPO_QJS_E_EXCEPTION);
      expect([f.name, f.message], ['TypeError', 'no']);
      expect(f.stack, contains('fails'));
      // Stacks are still read after a promise was polled.
      expect(sb.eval("throw new Error('after')").stack, contains('test.js'));

      expect(sb.callAndSettle('never').code, GOLPO_QJS_PENDING);
      expect(sb.fault, GOLPO_QJS_OK);
    });
  });

  group('error records', () {
    test('a thrown Error gives name, message and stack', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'throws-error.js');
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect(r.name, 'Error');
      expect(r.message, 'boom');
      expect(r.stack, contains('search'));
      expect(r.stack, contains('throws-error.js'));
      expect(sb.fault, GOLPO_QJS_OK);
      expect(sb.eval('1 + 1').value, 2);
    });

    test('a thrown non-Error is described without calling into it', () {
      final sb = _sandbox();
      final r = _runFixture(sb, 'throws-non-error.js');
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect(r.name, '');
      expect(r.message, 'uncaught non-error value (object)');
      expect(r.message, isNot(contains('hostile')));
    });

    test('thrown primitives are described by their string form', () {
      final sb = _sandbox();
      final cases = {
        "throw 'plain'": 'plain',
        'throw 42': '42',
        'throw null': 'null',
        'throw undefined': 'undefined',
        'throw 10n': '10',
        'throw Symbol("s")': 'uncaught symbol',
        'throw () => 1': 'uncaught non-error value (function)',
      };
      for (final MapEntry(key: src, value: message) in cases.entries) {
        final r = sb.eval(src);
        expect(r.code, GOLPO_QJS_E_EXCEPTION, reason: src);
        expect(r.message, message, reason: src);
      }
    });

    test('a syntax error names the file and line', () {
      final sb = _sandbox();
      final r = sb.eval('\n\nlet = = ;', file: 'bundle.js');
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect(r.name, 'SyntaxError');
      expect(r.stack, contains('bundle.js:3'));
    });

    test('hostile getters, proxies and replaced accessors never run while '
        'the record is read', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 200));
      final cases = {
        'getter on message': '''
          const e = new Error('x');
          Object.defineProperty(e, 'message', { get() { for (;;) {} } });
          throw e;''',
        'proxy prototype': '''
          const e = new Error('m');
          Object.setPrototypeOf(e, new Proxy({}, {
            get() { for (;;) {} }, getOwnPropertyDescriptor() { for (;;) {} },
            getPrototypeOf() { for (;;) {} } }));
          throw e;''',
        'replaced stack accessor': '''
          Object.defineProperty(Error.prototype, 'stack',
            { get() { for (;;) {} }, configurable: true });
          throw new RangeError('r');''',
        'getter on name in the chain': '''
          class E extends Error {}
          Object.defineProperty(E.prototype, 'name', { get() { for (;;) {} } });
          throw new E('n');''',
      };
      for (final MapEntry(key: name, value: src) in cases.entries) {
        final (r, wall) = _timed(() => sb.eval(src));
        expect(r.code, GOLPO_QJS_E_EXCEPTION, reason: '$name: $r');
        expect(wall, lessThan(const Duration(seconds: 2)), reason: name);
        expect(sb.fault, GOLPO_QJS_OK, reason: name);
      }
    });

    test('an InternalError thrown by the script is an ordinary exception', () {
      final sb = _sandbox();
      final r = sb.eval("throw new InternalError('mine')");
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect([r.name, r.message], ['InternalError', 'mine']);
      expect(sb.fault, GOLPO_QJS_OK);
    });

    test('long messages are truncated on a UTF-8 boundary', () {
      final sb = _sandbox();
      final r = sb.eval("throw new Error('é'.repeat(10000))");
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect(utf8.encode(r.message).length, lessThanOrEqualTo(4096));
      expect(r.message, 'é' * (4096 ~/ 2));
    });
  });

  group('isolation between sandboxes', () {
    test('globals do not leak (globals-leak writer and reader)', () {
      final a = _sandbox();
      final b = _sandbox();
      expect(_runFixture(a, 'globals-leak-writer.js').value, {
        'items': <Object?>[],
        'wrote': 42,
      });
      expect(_runFixture(b, 'globals-leak-reader.js').value, {
        'items': <Object?>[],
        'seen': 'undefined',
      });
    });

    test('prototype pollution stays inside its sandbox', () {
      final a = _sandbox();
      final b = _sandbox();
      expect(_runFixture(a, 'prototype-pollution.js').value, {
        'items': <Object?>[],
        'polluted': true,
      });
      expect(_runFixture(b, 'prototype-pollution-probe.js').value, {
        'items': <Object?>[],
        'polluted': false,
        'inArray': false,
        'hostObject': false,
      });
      // Results leaving the polluted sandbox carry only own properties.
      expect(a.eval('function echo(x) { return x; }').code, GOLPO_QJS_OK);
      expect(a.call('echo', '[{"k":[1]}]').value, {
        'k': [1],
      });
    });

    test('a fault in one sandbox leaves another untouched', () {
      final a = _sandbox(budget: const Duration(milliseconds: 30));
      final b = _sandbox();
      expect(b.eval('globalThis.state = 7').code, GOLPO_QJS_OK);
      expect(a.eval('while (true) {}').code, GOLPO_QJS_E_CPU_BUDGET);
      expect(b.eval('state').value, 7);
      expect(b.fault, GOLPO_QJS_OK);
    });
  });

  group('global inspection (API version 3)', () {
    int inspect(Sandbox sb, String name, List<int> kind) {
      final n = NativeBytes(name);
      final k = calloc<Int32>()..value = -1;
      final out = calloc<golpo_qjs_result>();
      try {
        final code = golpo_qjs_inspect_global(
          sb.handle,
          n.chars,
          n.length,
          k,
          out,
        );
        kind.add(k.value);
        return code;
      } finally {
        golpo_qjs_result_free(out);
        calloc.free(out);
        calloc.free(k);
        n.free();
      }
    }

    test('classifies globals without running any plugin code', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
              globalThis.hits = 0;
              function fn() {}
              globalThis.arrow = async () => 1;
              globalThis.num = 1;
              const lexical = function () {};
              Object.defineProperty(globalThis, 'getter',
                { get() { hits++; return fn; } });
              Object.defineProperty(globalThis, 'setter',
                { set(v) { hits++; } });
              globalThis.proxied = new Proxy(function () {},
                { get() { hits++; }, getOwnPropertyDescriptor() { hits++; } });
              0;
            ''').code,
        GOLPO_QJS_OK,
      );
      final expected = {
        'fn': GOLPO_QJS_GLOBAL_FUNCTION,
        'arrow': GOLPO_QJS_GLOBAL_FUNCTION,
        'proxied': GOLPO_QJS_GLOBAL_FUNCTION,
        'num': GOLPO_QJS_GLOBAL_NOT_FUNCTION,
        'getter': GOLPO_QJS_GLOBAL_ACCESSOR,
        'setter': GOLPO_QJS_GLOBAL_ACCESSOR,
        'lexical': GOLPO_QJS_GLOBAL_ABSENT,
        'missing': GOLPO_QJS_GLOBAL_ABSENT,
      };
      for (final MapEntry(:key, :value) in expected.entries) {
        final kind = <int>[];
        expect(inspect(sb, key, kind), GOLPO_QJS_OK, reason: key);
        expect(kind.single, value, reason: key);
      }
      expect(sb.eval('hits').value, 0);
    });

    test('rejects bad arguments and reports faults', () {
      final sb = _sandbox(budget: const Duration(milliseconds: 20));
      final kind = <int>[];
      expect(inspect(sb, '', kind), GOLPO_QJS_E_INVALID_ARGUMENT);
      expect(kind.single, GOLPO_QJS_GLOBAL_ABSENT);
      expect(sb.eval('while (true) {}').code, GOLPO_QJS_E_CPU_BUDGET);
      expect(inspect(sb, 'x', kind), GOLPO_QJS_E_FAULTED);
      expect(kind.last, GOLPO_QJS_GLOBAL_ABSENT);
    });
  });

  group('library surface', () {
    test('only golpo_qjs_* symbols are exported and no ambient imports '
        'exist', () {
      final lib = _loadedLibraryPath();
      final script = [
        'tool/check_exports.sh',
        'packages/golpo_plugin_host/tool/check_exports.sh',
      ].firstWhere((p) => File(p).existsSync());
      final r = Process.runSync('bash', [script, lib]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    }, testOn: 'mac-os || linux');
  });
}
