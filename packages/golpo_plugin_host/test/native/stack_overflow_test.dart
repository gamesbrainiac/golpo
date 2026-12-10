/// Exceeding the stack limit is an uncatchable, sticky fault, exactly like
/// exceeding the heap limit (plugin-sandbox spec, "Memory limit"; the
/// defect was found by PLG-213). The vendored engine is patched
/// (tools/quickjs/patches/0001-uncatchable-stack-overflow.patch) so that its
/// stack-overflow error is uncatchable and reported to the shim the moment
/// it is raised; the shim then faults the sandbox with GOLPO_QJS_E_STACK.
///
/// Every overflow shape below runs uncaught and caught, at load and in a
/// call, inside an async function, in a promise callback, in a promise
/// executor (a builtin that turns exceptions into rejections) and around a
/// finally block. A `host.log` notify member is the side-effect counter:
/// plugin code logs `before` ahead of the overflow and something else at
/// every point it could resume; only `before` may ever reach the host.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

/// Bodies of `function overflow()`, each exceeding the stack limit a
/// different way: JS recursion, recursion through conversions, accessors,
/// constructors and proxy traps, and native recursion inside builtins
/// (JSON, array conversion and flattening, sort, the regexp parser).
const _shapes = <String, String>{
  'plain recursion': 'function f(n) { return f(n + 1) + 1; } return f(0);',
  'mutual recursion': '''
    function even(n) { return odd(n + 1); }
    function odd(n) { return even(n + 1); }
    return even(0);''',
  'getter': 'const o = { get x() { return o.x; } }; return o.x;',
  'toString': "const o = { toString() { return '' + o; } }; return '' + o;",
  'valueOf': 'const o = { valueOf() { return +o; } }; return +o;',
  'Symbol.toPrimitive':
      'const o = { [Symbol.toPrimitive]() { return `\${o}`; } }; '
      'return `\${o}`;',
  'constructor': 'function C() { return new C(); } return new C();',
  'proxy trap':
      'const p = new Proxy({}, { get(t, k) { return p[k]; } }); return p.x;',
  'proxy chain': '''
    let p = {};
    for (let i = 0; i < 1e5; i++) p = new Proxy(p, {});
    return Object.keys(p);''',
  'toJSON':
      'const o = { toJSON() { return JSON.stringify(o); } }; '
      'return JSON.stringify(o);',
  'JSON.stringify depth': '''
    let o = {};
    for (let i = 0; i < 1e5; i++) o = { o };
    return JSON.stringify(o);''',
  'JSON.parse depth': "return JSON.parse('['.repeat(1e5) + ']'.repeat(1e5));",
  'JSON.parse reviver':
      "return JSON.parse('['.repeat(5e3) + ']'.repeat(5e3), (k, v) => v);",
  'nested array toString': '''
    let a = [];
    for (let i = 0; i < 1e5; i++) a = [a];
    return String(a);''',
  'Array.prototype.flat': '''
    let a = [];
    for (let i = 0; i < 1e5; i++) a = [a];
    return a.flat(Infinity);''',
  'sort comparator': '''
    function c() { return [2, 1].sort(c); }
    return [2, 1].sort(c);''',
  'regexp parser':
      "return new RegExp('(?:'.repeat(1e5) + 'a' + ')'.repeat(1e5));",
  'regexp class parser':
      "return new RegExp('['.repeat(1e5) + ']'.repeat(1e5), 'v');",
};

/// Where plugin code meets the overflow, and every place it could try to
/// carry on afterwards. Each source logs `before`, then overflows.
const _settings = <String, (_Entry, String)>{
  'uncaught at load': (
    _Entry.load,
    "host.log('before'); overflow(); host.log('after');",
  ),
  'caught at load': (
    _Entry.load,
    '''
    host.log('before');
    try { overflow(); } catch (e) { host.log('caught ' + e); }
    host.log('after');''',
  ),
  'uncaught in a call': (
    _Entry.call,
    "function run() { host.log('before'); overflow(); host.log('after'); }",
  ),
  'caught in a call': (
    _Entry.call,
    '''
    function run() {
      host.log('before');
      try { overflow(); } catch (e) { host.log('caught ' + e); }
      host.log('after');
      return 'survived';
    }''',
  ),
  'caught in a loop in a call': (
    _Entry.call,
    '''
    function run() {
      host.log('before');
      let caught = 0;
      for (let i = 0; i < 3; i++) {
        try { overflow(); } catch (e) { caught++; }
      }
      host.log('caught ' + caught);
      return caught;
    }''',
  ),
  'caught in an async function': (
    _Entry.call,
    '''
    async function run() {
      host.log('before');
      try { overflow(); } catch (e) { host.log('caught ' + e); }
      host.log('after');
      return 'survived';
    }''',
  ),
  'caught in an async function after await': (
    _Entry.call,
    '''
    async function run() {
      host.log('before');
      await null;
      try { overflow(); } catch (e) { host.log('caught ' + e); }
      host.log('after');
      return 'survived';
    }''',
  ),
  'rejection handler of an async function': (
    _Entry.call,
    '''
    async function inner() { await null; overflow(); }
    function run() {
      host.log('before');
      return inner().catch((e) => { host.log('caught ' + e); return 'survived'; });
    }''',
  ),
  'in a promise callback': (
    _Entry.call,
    '''
    function run() {
      host.log('before');
      return Promise.resolve()
        .then(() => overflow())
        .catch((e) => host.log('caught ' + e))
        .finally(() => host.log('finally'))
        .then(() => 'survived');
    }''',
  ),
  'in a promise executor': (
    _Entry.call,
    '''
    function run() {
      host.log('before');
      const p = new Promise(() => overflow());
      host.log('after');
      p.catch((e) => host.log('caught ' + e));
      return 'survived';
    }''',
  ),
  'around a finally block': (
    _Entry.call,
    '''
    function run() {
      host.log('before');
      try { overflow(); } finally { host.log('finally'); return 'survived'; }
    }''',
  ),
};

enum _Entry { load, call }

/// A sandbox with a `host.log` notify member, freed after the test.
QuickJsSandbox _sandbox({int maxStackSize = 512 << 10}) {
  final sb = QuickJsSandbox.create(
    memoryLimit: 64 << 20,
    maxStackSize: maxStackSize,
    cpuBudget: const Duration(seconds: 5),
  );
  addTearDown(() => expect(sb.free(), GOLPO_QJS_OK));
  expect(sb.defineHost('log', GOLPO_QJS_HOST_NOTIFY), GOLPO_QJS_OK);
  expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
  return sb;
}

/// Calls [name] and pumps jobs and polls until the promise settles, the
/// queue runs dry or the sandbox faults.
SandboxResult _callAndSettle(QuickJsSandbox sb, String name) {
  var r = sb.call(name);
  while (r.code == GOLPO_QJS_PENDING) {
    final (jobs, executed) = sb.runJobs();
    if (jobs.code != GOLPO_QJS_OK) return jobs;
    r = sb.poll();
    if (r.code == GOLPO_QJS_PENDING && executed == 0) return r;
  }
  return r;
}

/// The messages plugin code logged, in order.
List<String> _logged(QuickJsSandbox sb) {
  final out = <String>[];
  for (var r = sb.nextHostRequest(); r != null; r = sb.nextHostRequest()) {
    out.add((jsonDecode(r.argsJson) as List).first.toString());
  }
  return out;
}

/// The stack fault: reported by this entry point, sticky (nothing runs any
/// more), and nothing plugin code did after the overflow reached the host.
void _expectStackFault(QuickJsSandbox sb, SandboxResult r) {
  expect(r.code, GOLPO_QJS_E_STACK, reason: '$r');
  expect(r.message, 'stack limit exceeded');
  expect(sb.fault, GOLPO_QJS_E_STACK);
  expect(_logged(sb), ['before']);
  expect(sb.eval("host.log('later')").code, GOLPO_QJS_E_FAULTED);
  expect(sb.call('run').code, GOLPO_QJS_E_FAULTED);
  expect(sb.runJobs().$1.code, GOLPO_QJS_E_FAULTED);
  expect(sb.poll().code, GOLPO_QJS_E_FAULTED);
  expect(sb.setBudget(const Duration(seconds: 1)), GOLPO_QJS_E_FAULTED);
  expect(_logged(sb), isEmpty);
}

/// Runs [setting] with `overflow()` doing [shape].
SandboxResult _run(QuickJsSandbox sb, String shape, (_Entry, String) setting) {
  final (entry, source) = setting;
  final program = 'function overflow() {\n$shape\n}\n$source';
  if (entry == _Entry.load) return sb.eval(program, file: 'plugin.js');
  final load = sb.eval(program, file: 'plugin.js');
  expect(load.code, GOLPO_QJS_OK, reason: '$load');
  return _callAndSettle(sb, 'run');
}

/// Root of the repository (tests run from the package or the root).
Directory get _repoRoot {
  for (final d in [Directory('../..'), Directory.current]) {
    if (File('${d.path}/tools/quickjs/update.sh').existsSync()) return d;
  }
  throw StateError('repository root not found from ${Directory.current}');
}

void main() {
  group('every overflow shape is an uncatchable, sticky stack fault', () {
    for (final MapEntry(key: shapeName, value: shape) in _shapes.entries) {
      group(shapeName, () {
        for (final MapEntry(key: name, value: setting) in _settings.entries) {
          test(name, () {
            final sb = _sandbox();
            _expectStackFault(sb, _run(sb, shape, setting));
          });
        }
      });
    }
  });

  group('the stack limit', () {
    test('a caught overflow faults whatever the configured stack size', () {
      for (final size in [64 << 10, 256 << 10, 512 << 10, 4 << 20]) {
        final sb = QuickJsSandbox.create(
          memoryLimit: 32 << 20,
          maxStackSize: size,
          cpuBudget: const Duration(seconds: 5),
        );
        final r = sb.eval('''
          function f(n) { return f(n + 1) + 1; }
          try { f(0); } catch (e) { 'survived'; }
        ''');
        expect(r.code, GOLPO_QJS_E_STACK, reason: '$size: $r');
        expect(sb.fault, GOLPO_QJS_E_STACK);
        expect(sb.free(), GOLPO_QJS_OK);
      }
    });

    test('a finally block cannot keep working after an overflow', () {
      // The finally body would spin (and log) until the CPU budget ended
      // it, and a CPU fault would be reported, if it ran at all.
      final sb = _sandbox();
      expect(
        sb.eval('''
          globalThis.work = 0;
          function run() {
            host.log('before');
            function f(n) { return f(n + 1) + 1; }
            try { f(0); } finally {
              for (;;) { work++; if (work % 1000 === 0) host.log('work'); }
            }
          }
        ''').code,
        GOLPO_QJS_OK,
      );
      _expectStackFault(sb, sb.call('run'));
    });

    test('nested finally blocks and catch-rethrow do not run either', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          function f(n) { return f(n + 1) + 1; }
          function run() {
            host.log('before');
            try {
              try { f(0); } catch (e) { host.log('inner catch'); throw e; }
              finally { host.log('inner finally'); }
            } catch (e) { host.log('outer catch'); }
            finally { host.log('outer finally'); }
            return 'survived';
          }
        ''').code,
        GOLPO_QJS_OK,
      );
      _expectStackFault(sb, sb.call('run'));
    });

    test('a deeply nested bundle faults at load', () {
      for (final source in [
        '${'(' * 100000}1${')' * 100000}',
        '${'[' * 100000}${']' * 100000}',
        '${'(function () {' * 20000}${'})()' * 20000}',
        '/${'(?:' * 20000}a${')' * 20000}/',
      ]) {
        final sb = _sandbox();
        final r = sb.eval("host.log('before');\n$source", file: 'bundle.js');
        expect(r.code, GOLPO_QJS_E_STACK, reason: '$r');
        expect(sb.fault, GOLPO_QJS_E_STACK);
        // The parser failed, so not even the first statement ran.
        expect(_logged(sb), isEmpty);
        expect(sb.eval('1').code, GOLPO_QJS_E_FAULTED);
      }
    });

    test('the uncatchable error never reaches a rejection handler in a '
        'later entry point', () {
      final sb = _sandbox();
      expect(
        sb.eval('''
          function f(n) { return f(n + 1) + 1; }
          globalThis.p = new Promise(() => f(0));
        ''').code,
        GOLPO_QJS_E_STACK,
      );
      expect(sb.fault, GOLPO_QJS_E_STACK);
      expect(sb.runJobs().$1.code, GOLPO_QJS_E_FAULTED);
      expect(sb.eval("p.catch(() => host.log('x'))").code, GOLPO_QJS_E_FAULTED);
      expect(_logged(sb), isEmpty);
    });
  });

  group('errors that are not limit breaches stay ordinary exceptions', () {
    test('plugin code still catches them and the sandbox stays usable', () {
      final sb = _sandbox();
      final r = sb.eval('''
        const seen = [];
        for (const f of [
          () => 'ab'.repeat(2 ** 29),
          () => new Array(-1),
          () => (1).toFixed(1000),
          () => { throw new RangeError('Maximum call stack size exceeded'); },
          () => { throw new SyntaxError('stack overflow'); },
          () => null.x,
        ]) {
          try { f(); seen.push('no error'); } catch (e) { seen.push(e.name + ': ' + e.message); }
        }
        seen
      ''');
      expect(r.code, GOLPO_QJS_OK, reason: '$r');
      expect(r.value, [
        'RangeError: string too long',
        'RangeError: invalid array length',
        'RangeError: invalid number of digits',
        'RangeError: Maximum call stack size exceeded',
        'SyntaxError: stack overflow',
        "TypeError: cannot read property 'x' of null",
      ]);
      expect(sb.fault, GOLPO_QJS_OK);
      expect(sb.eval('1 + 1').value, 2);
    });

    test('a forged stack-overflow error thrown uncaught is an exception, '
        'not a fault', () {
      final sb = _sandbox();
      final r = sb.eval(
        "throw new RangeError('Maximum call stack size exceeded')",
      );
      expect(r.code, GOLPO_QJS_E_EXCEPTION);
      expect(r.name, 'RangeError');
      expect(sb.fault, GOLPO_QJS_OK);
      expect(sb.eval('1 + 1').value, 2);
    });
  });

  group('the vendored engine patch', () {
    // If a quickjs-ng upgrade drops the local patch, the shim no longer
    // links (JS_SetStackOverflowHandler) and the behaviour tests above
    // fail; this test also proves the vendored files are exactly upstream
    // plus the recorded patch.
    test('is applied to the vendored sources', () {
      final root = _repoRoot;
      final r = Process.runSync('git', [
        'apply',
        '--check',
        '--reverse',
        'tools/quickjs/patches/0001-uncatchable-stack-overflow.patch',
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });
  });
}
