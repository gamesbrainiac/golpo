// Plugin runtime lifecycle (task 2.5 of add-plugin-runtime): the worker
// isolate per plugin, the state machine, the bundle hash re-check, one
// evaluation under limits and the entry-point check, against real QuickJS
// (the native library is built by hook/build.dart).
//
// Determinism: tests wait on events (futures, the state stream, isolate exit
// notifications), never on fixed delays. CPU limits are measured in thread
// CPU time by the shim, so a loaded machine only makes them slower, not
// different.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// Small limits so faults come quickly.
const _fast = SandboxLimits(
  memoryBytes: 16 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 300),
);

const _search = {PluginCapability.search};

const _okSearch = '''
async function search(q) { return { items: [], q: q }; }
async function getDetails(id) { return { id: id }; }
''';

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// Writes [source] as a stored bundle and returns a runtime for it.
PluginRuntime _runtime(
  String source, {
  Set<PluginCapability> capabilities = _search,
  SandboxLimits limits = _fast,
  String? sha256,
}) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync(source);
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: 'test.plugin.$_n',
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: sha256 ?? _sha(file.readAsBytesSync()),
    ),
    limits: limits,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  return rt;
}

/// Completes when [isolate] has exited. Attach before causing the exit.
Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

/// Records every state the runtime moves through.
List<PluginRuntimeState> _record(PluginRuntime rt) {
  final seen = <PluginRuntimeState>[];
  rt.states.listen(seen.add);
  return seen;
}

Matcher _fault(PluginFaultReason reason, {String? entryPoint}) =>
    isA<PluginFault>()
        .having((f) => f.reason, 'reason', reason)
        .having((f) => f.code, 'code', 'plugin-fault')
        .having((f) => f.entryPoint, 'entryPoint', entryPoint);

/// Loads [rt], expects the load to fail with [matcher], and checks the
/// failure left the runtime unloaded with its worker gone.
Future<void> _expectLoadFails(PluginRuntime rt, Matcher matcher) async {
  final load = rt.load();
  final isolate = await _workerOf(rt);
  final exited = isolate == null ? null : _exitOf(isolate);
  await expectLater(load, throwsA(matcher));
  expect(rt.state, PluginRuntimeState.unloaded);
  expect(rt.lastFailure, matcher);
  expect(rt.workerIsolate, isNull);
  await exited;
}

/// The worker isolate of a loading runtime, once spawned (null when the
/// load already ended).
Future<Isolate?> _workerOf(PluginRuntime rt) async {
  while (rt.workerIsolate == null && rt.state == PluginRuntimeState.loading) {
    await Future<void>.delayed(Duration.zero);
  }
  return rt.workerIsolate;
}

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-lifecycle-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('transition table', () {
    const s = PluginRuntimeState.values;
    final allowed = {
      'unloaded': {'loading', 'suspended', 'disposed'},
      'loading': {'ready', 'unloaded', 'disposed'},
      'ready': {'busy', 'unloaded', 'suspended', 'disposed'},
      'busy': {'ready', 'unloaded', 'disposed'},
      'suspended': {'unloaded', 'disposed'},
      'disposed': <String>{},
    };

    test('has exactly the six states of the spec', () {
      expect(s.map((e) => e.name), [
        'unloaded',
        'loading',
        'ready',
        'busy',
        'suspended',
        'disposed',
      ]);
    });

    for (final from in s) {
      for (final to in s) {
        final ok = allowed[from.name]!.contains(to.name);
        test('${from.name} -> ${to.name} is ${ok ? '' : 'not '}allowed', () {
          expect(from.canMoveTo(to), ok);
        });
      }
    }
  });

  group('happy path', () {
    final bundles = <PluginCapability, String>{
      PluginCapability.search: _okSearch,
      PluginCapability.source: 'async function getDownload() { return 1; }',
      PluginCapability.account: '''
        async function signIn() {} async function signOut() {}
        async function getAccount() { return { name: 'a' }; }
        async function acquire() {}''',
      PluginCapability.metadata: 'async function lookupMetadata() {}',
      PluginCapability.progressSync:
          'async function pushProgress() {} async function pullProgress() {}',
      PluginCapability.texts:
          'async function searchTexts() {} async function getTextDownload() {}',
    };
    for (final MapEntry(key: cap, value: source) in bundles.entries) {
      test('a ${cap.wireName} plugin loads and becomes ready', () async {
        final rt = _runtime(source, capabilities: {cap});
        expect(rt.entryPoints, cap.entryPoints);
        await rt.load();
        expect(rt.state, PluginRuntimeState.ready);
        expect(rt.lastFailure, isNull);
        await rt.call(cap.entryPoints.last);
        expect(rt.state, PluginRuntimeState.ready);
      });
    }

    test('a plugin with every capability checks every entry point', () async {
      final rt = _runtime(
        bundles.values.join('\n'),
        capabilities: PluginCapability.values.toSet(),
      );
      expect(rt.entryPoints, hasLength(12));
      await rt.load();
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('load, call, dispose emit every state in order', () async {
      final rt = _runtime(_okSearch);
      final seen = _record(rt);
      expect(rt.state, PluginRuntimeState.unloaded);
      await rt.load();
      final result = rt.call('search', ['dune']);
      expect(rt.state, PluginRuntimeState.busy);
      expect(await result, {'items': <Object?>[], 'q': 'dune'});
      expect(rt.state, PluginRuntimeState.ready);
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      expect(await rt.dispose(), isTrue, reason: 'native runtime freed');
      await exited;
      expect(seen, [
        PluginRuntimeState.loading,
        PluginRuntimeState.ready,
        PluginRuntimeState.busy,
        PluginRuntimeState.ready,
        PluginRuntimeState.disposed,
      ]);
    });

    test('the bundle is evaluated exactly once per runtime', () async {
      final rt = _runtime('''
        globalThis.evaluations = (globalThis.evaluations || 0) + 1;
        async function search() { return evaluations; }
        async function getDetails() {}
      ''');
      await rt.load();
      expect(await rt.call('search'), 1);
      expect(await rt.call('search'), 1);
      // A new runtime evaluates its own copy once.
      await rt.unload();
      await rt.load();
      expect(await rt.call('search'), 1);
    });

    test('the completion value of the bundle is ignored', () async {
      final rt = _runtime('$_okSearch\n(function () {});');
      await rt.load();
      expect(rt.state, PluginRuntimeState.ready);
    });
  });

  group('legal transitions', () {
    test('ready -> unloaded -> loading -> ready (unload and reload)', () async {
      final rt = _runtime(_okSearch);
      await rt.load();
      final exited = _exitOf(rt.workerIsolate!);
      expect(await rt.unload(), isTrue);
      await exited;
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.workerIsolate, isNull);
      await rt.load();
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('ready -> suspended -> unloaded -> ready (suspend, resume)', () async {
      final rt = _runtime(_okSearch);
      final seen = _record(rt);
      await rt.load();
      final exited = _exitOf(rt.workerIsolate!);
      await rt.suspend();
      await exited;
      expect(rt.state, PluginRuntimeState.suspended);
      expect(rt.workerIsolate, isNull);
      rt.resume();
      expect(rt.state, PluginRuntimeState.unloaded);
      await rt.load();
      await Future<void>.delayed(Duration.zero);
      expect(seen, [
        PluginRuntimeState.loading,
        PluginRuntimeState.ready,
        PluginRuntimeState.suspended,
        PluginRuntimeState.unloaded,
        PluginRuntimeState.loading,
        PluginRuntimeState.ready,
      ]);
    });

    test('unloaded -> suspended', () async {
      final rt = _runtime(_okSearch);
      await rt.suspend();
      expect(rt.state, PluginRuntimeState.suspended);
    });

    test('suspended, unloaded and busy -> disposed', () async {
      final a = _runtime(_okSearch);
      await a.suspend();
      expect(await a.dispose(), isTrue);
      expect(a.state, PluginRuntimeState.disposed);

      final b = _runtime(_okSearch);
      expect(await b.dispose(), isTrue);
      expect(b.state, PluginRuntimeState.disposed);

      final c = _runtime(
        'async function search() { while (true) {} } '
        'async function getDetails() {}',
        limits: const SandboxLimits(
          memoryBytes: 16 << 20,
          stackBytes: 256 << 10,
          cpuBudget: Duration(seconds: 60),
        ),
      );
      await c.load();
      final call = c.call('search');
      expect(c.state, PluginRuntimeState.busy);
      final exited = _exitOf(c.workerIsolate!);
      // The cancel flag interrupts the loop long before its 60 s budget.
      final disposed = c.dispose();
      await expectLater(call, throwsA(isA<PluginRuntimeDisposed>()));
      await disposed;
      await exited;
      expect(c.state, PluginRuntimeState.disposed);
    });
  });

  group('illegal transitions are refused with a typed error', () {
    Matcher illegal(PluginRuntimeState from, String op) => throwsA(
      isA<IllegalTransition>()
          .having((e) => e.from, 'from', from)
          .having((e) => e.operation, 'operation', op),
    );

    test('from unloaded: call, unload, resume', () async {
      final rt = _runtime(_okSearch);
      await expectLater(rt.call('search'), illegal(rt.state, 'call'));
      await expectLater(rt.unload(), illegal(rt.state, 'unload'));
      expect(rt.resume, illegal(rt.state, 'resume'));
      expect(rt.state, PluginRuntimeState.unloaded);
    });

    test('from loading: load, call, unload, suspend, resume', () async {
      final rt = _runtime(_okSearch);
      final load = rt.load();
      const from = PluginRuntimeState.loading;
      await expectLater(rt.load(), illegal(from, 'load'));
      await expectLater(rt.call('search'), illegal(from, 'call'));
      await expectLater(rt.unload(), illegal(from, 'unload'));
      await expectLater(rt.suspend(), illegal(from, 'suspend'));
      expect(rt.resume, illegal(from, 'resume'));
      await load;
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('from ready: load, resume', () async {
      final rt = _runtime(_okSearch);
      await rt.load();
      await expectLater(rt.load(), illegal(rt.state, 'load'));
      expect(rt.resume, illegal(rt.state, 'resume'));
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('from busy: load, call, unload, suspend, resume', () async {
      final rt = _runtime(_okSearch);
      await rt.load();
      final call = rt.call('search');
      const from = PluginRuntimeState.busy;
      await expectLater(rt.load(), illegal(from, 'load'));
      await expectLater(rt.call('search'), illegal(from, 'call'));
      await expectLater(rt.unload(), illegal(from, 'unload'));
      await expectLater(rt.suspend(), illegal(from, 'suspend'));
      expect(rt.resume, illegal(from, 'resume'));
      await call;
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('from suspended: load, call, unload, suspend', () async {
      final rt = _runtime(_okSearch);
      await rt.suspend();
      const from = PluginRuntimeState.suspended;
      await expectLater(rt.load(), illegal(from, 'load'));
      await expectLater(rt.call('search'), illegal(from, 'call'));
      await expectLater(rt.unload(), illegal(from, 'unload'));
      await expectLater(rt.suspend(), illegal(from, 'suspend'));
      expect(rt.state, PluginRuntimeState.suspended);
    });

    test('from disposed: everything but dispose', () async {
      final rt = _runtime(_okSearch);
      await rt.dispose();
      final disposed = throwsA(isA<PluginRuntimeDisposed>());
      await expectLater(rt.load(), disposed);
      await expectLater(rt.call('search'), disposed);
      await expectLater(rt.unload(), disposed);
      await expectLater(rt.suspend(), disposed);
      expect(rt.resume, disposed);
      expect(rt.state, PluginRuntimeState.disposed);
    });

    test('an entry point the capabilities do not declare is refused', () {
      final rt = _runtime(_okSearch);
      return expectLater(rt.call('acquire'), throwsArgumentError);
    });
  });

  group('bundle hash re-check', () {
    test('a bundle changed after install is damaged and never evaluated', () {
      // Would fault with cpu-limit if a single byte of it were evaluated.
      final rt = _runtime(
        'while (true) {}\n$_okSearch',
        sha256: _sha('$_okSearch\n'.codeUnits),
      );
      return _expectLoadFails(
        rt,
        isA<PluginDamaged>()
            .having((d) => d.error.codeName, 'code', 'package.hash-mismatch')
            .having((d) => d.status, 'status', 'damaged')
            .having((d) => d.offersReinstall, 'offersReinstall', isTrue),
      );
    });

    test('one changed byte is a mismatch', () async {
      final rt = _runtime(_okSearch);
      final path = rt.bundle.bundlePath;
      final bytes = File(path).readAsBytesSync();
      bytes[0] ^= 1;
      File(path).writeAsBytesSync(bytes);
      await _expectLoadFails(
        rt,
        isA<PluginDamaged>().having(
          (d) => d.error.codeName,
          'code',
          'package.hash-mismatch',
        ),
      );
    });

    test('a missing bundle file is damaged (unreadable)', () async {
      final rt = _runtime(_okSearch);
      File(rt.bundle.bundlePath).deleteSync();
      await _expectLoadFails(
        rt,
        isA<PluginDamaged>().having(
          (d) => d.error.codeName,
          'code',
          'package.unreadable',
        ),
      );
    });

    test('a bundle larger than the package limit is not read', () async {
      final rt = _runtime(_okSearch);
      File(rt.bundle.bundlePath)
          .writeAsBytesSync(Uint8List(maxPackageBytes + 1));
      await _expectLoadFails(
        rt,
        isA<PluginDamaged>().having(
          (d) => d.error.codeName,
          'code',
          'package.too-large',
        ),
      );
    });

    test('a repaired bundle loads again', () async {
      final rt = _runtime(_okSearch);
      final path = rt.bundle.bundlePath;
      File(path).writeAsStringSync('$_okSearch//tampered');
      await _expectLoadFails(rt, isA<PluginDamaged>());
      File(path).writeAsStringSync(_okSearch);
      await rt.load();
      expect(rt.state, PluginRuntimeState.ready);
      expect(rt.lastFailure, isNull);
    });
  });

  group('evaluation faults', () {
    test('a top-level throw is an exception fault', () async {
      final rt = _runtime("throw new Error('boom');\n$_okSearch");
      await _expectLoadFails(rt, _fault(PluginFaultReason.exception));
      expect((rt.lastFailure! as PluginFault).message, contains('boom'));
    });

    test('a syntax error is an exception fault', () async {
      final rt = _runtime('function search( {');
      await _expectLoadFails(rt, _fault(PluginFaultReason.exception));
      expect((rt.lastFailure! as PluginFault).message, contains('SyntaxError'));
    });

    test('an ES module export is a syntax error (bundles are scripts)', () {
      final rt = _runtime('export async function search() {}');
      return _expectLoadFails(rt, _fault(PluginFaultReason.exception));
    });

    test('a top-level infinite loop is a cpu-limit fault', () async {
      final rt = _runtime('while (true) {}\n$_okSearch');
      await _expectLoadFails(rt, _fault(PluginFaultReason.cpuLimit));
    });

    test('a top-level allocation bomb is a memory-limit fault', () async {
      final rt = _runtime(
        "const hoard = []; while (true) { hoard.push('x'.repeat(1 << 20) "
        '+ hoard.length); }\n$_okSearch',
      );
      await _expectLoadFails(rt, _fault(PluginFaultReason.memoryLimit));
    });

    test('top-level runaway recursion is a memory-limit fault', () async {
      final rt = _runtime('(function f() { f(); })();\n$_okSearch');
      await _expectLoadFails(rt, _fault(PluginFaultReason.memoryLimit));
    });

    test('a fault at load can be retried and fails the same way', () async {
      final rt = _runtime('while (true) {}\n$_okSearch');
      await _expectLoadFails(rt, _fault(PluginFaultReason.cpuLimit));
      await _expectLoadFails(rt, _fault(PluginFaultReason.cpuLimit));
    });
  });

  group('required entry points', () {
    test('a missing entry point fails the load naming it', () async {
      final rt = _runtime("async function getDetails() { return 'x'; }");
      await _expectLoadFails(
        rt,
        _fault(PluginFaultReason.missingEntryPoint, entryPoint: 'search'),
      );
    });

    test('every capability is checked, not only the first', () async {
      final rt = _runtime(
        _okSearch,
        capabilities: {PluginCapability.search, PluginCapability.source},
      );
      await _expectLoadFails(
        rt,
        _fault(PluginFaultReason.missingEntryPoint, entryPoint: 'getDownload'),
      );
    });

    test('a non-function value is not an entry point', () async {
      final rt = _runtime(
        'var search = { items: [] }; async function getDetails() {}',
      );
      await _expectLoadFails(
        rt,
        _fault(PluginFaultReason.missingEntryPoint, entryPoint: 'search'),
      );
    });

    test('an accessor is not an entry point and its getter never runs', () {
      // If the host read the property, the getter would loop until the CPU
      // budget ran out and the load would fail with cpu-limit instead.
      final rt = _runtime('''
        Object.defineProperty(globalThis, 'search', {
          get() { while (true) {} },
          enumerable: true,
        });
        async function getDetails() {}
      ''');
      return _expectLoadFails(
        rt,
        _fault(PluginFaultReason.missingEntryPoint, entryPoint: 'search'),
      );
    });

    test('a lexical binding is not a global entry point', () {
      final rt = _runtime(
        'const search = async () => ({}); async function getDetails() {}',
      );
      return _expectLoadFails(
        rt,
        _fault(PluginFaultReason.missingEntryPoint, entryPoint: 'search'),
      );
    });

    test('a function assigned to globalThis is an entry point', () async {
      final rt = _runtime('''
        globalThis.search = async () => ({ items: [1] });
        globalThis.getDetails = function () { return {}; };
      ''');
      await rt.load();
      expect(await rt.call('search'), {
        'items': [1],
      });
    });
  });

  group('minimal call', () {
    test(
      'a throwing entry point is an exception fault; runtime kept',
      () async {
        final rt = _runtime('''
          async function search() { throw new Error('boom'); }
          async function getDetails() { return 'ok'; }
        ''');
        await rt.load();
        await expectLater(
          rt.call('search'),
          throwsA(_fault(PluginFaultReason.exception, entryPoint: 'search')),
        );
        expect(rt.state, PluginRuntimeState.ready);
        expect(await rt.call('getDetails'), 'ok');
      },
    );

    test(
      'a runaway call faults with cpu-limit and frees the runtime',
      () async {
        final rt = _runtime('''
        async function search() { while (true) {} }
        async function getDetails() { return 'ok'; }
      ''');
        await rt.load();
        final exited = _exitOf(rt.workerIsolate!);
        await expectLater(
          rt.call('search'),
          throwsA(_fault(PluginFaultReason.cpuLimit, entryPoint: 'search')),
        );
        expect(rt.state, PluginRuntimeState.unloaded);
        expect(
          rt.lastFailure,
          _fault(PluginFaultReason.cpuLimit, entryPoint: 'search'),
        );
        await exited;
        await rt.load();
        expect(await rt.call('getDetails'), 'ok');
      },
    );

    test('a refused result is invalid-output; runtime kept', () async {
      final rt = _runtime('''
        async function search() { return { get x() { while (true) {} } }; }
        async function getDetails() { return new Array(6000).fill(0); }
      ''');
      await rt.load();
      await expectLater(
        rt.call('search'),
        throwsA(_fault(PluginFaultReason.invalidOutput, entryPoint: 'search')),
      );
      await expectLater(
        rt.call('getDetails'),
        throwsA(
          _fault(PluginFaultReason.outputLimit, entryPoint: 'getDetails'),
        ),
      );
      expect(rt.state, PluginRuntimeState.ready);
    });
  });

  group('dispose', () {
    test('during load, before the worker answers', () async {
      final rt = _runtime(_okSearch);
      final load = rt.load();
      final disposed = rt.dispose();
      expect(rt.state, PluginRuntimeState.disposed);
      await expectLater(load, throwsA(isA<PluginRuntimeDisposed>()));
      await disposed;
      expect(rt.workerIsolate, isNull);
    });

    test('during the evaluation of runaway top-level code', () async {
      final rt = _runtime(
        'while (true) {}\n$_okSearch',
        limits: const SandboxLimits(
          memoryBytes: 16 << 20,
          stackBytes: 256 << 10,
          cpuBudget: Duration(seconds: 60),
        ),
      );
      final load = rt.load();
      final isolate = (await _workerOf(rt))!;
      final exited = _exitOf(isolate);
      // The cancel flag interrupts the loop long before its 60 s budget.
      final disposed = rt.dispose();
      await expectLater(load, throwsA(isA<PluginRuntimeDisposed>()));
      await disposed;
      await exited;
      expect(rt.state, PluginRuntimeState.disposed);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('twice, and concurrently, is harmless', () async {
      final rt = _runtime(_okSearch);
      final seen = _record(rt);
      await rt.load();
      final exited = _exitOf(rt.workerIsolate!);
      final first = rt.dispose();
      final second = rt.dispose();
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(await rt.dispose(), isTrue);
      await exited;
      await Future<void>.delayed(Duration.zero);
      expect(seen.where((s) => s == PluginRuntimeState.disposed), hasLength(1));
    });
  });

  group('worker crash', () {
    test(
      'a worker that dies while ready leaves the runtime unloaded',
      () async {
        final rt = _runtime(_okSearch);
        await rt.load();
        final unloaded = rt.states.firstWhere(
          (s) => s == PluginRuntimeState.unloaded,
        );
        rt.workerIsolate!.kill(priority: Isolate.immediate);
        await unloaded;
        expect(rt.state, PluginRuntimeState.unloaded);
        expect(rt.lastFailure, _fault(PluginFaultReason.runtimeError));
        expect(rt.workerIsolate, isNull);
        // The next load starts a fresh worker.
        await rt.load();
        expect(await rt.call('search', ['x']), {
          'items': <Object?>[],
          'q': 'x',
        });
      },
    );

    test('a worker that dies during a call fails the call', () async {
      final rt = _runtime('''
        async function search() { while (true) {} }
        async function getDetails() {}
      ''');
      await rt.load();
      final exited = _exitOf(rt.workerIsolate!);
      final call = rt.call('search');
      rt.workerIsolate!.kill(priority: Isolate.immediate);
      // Either the kill or the CPU limit ends the call first; both are a
      // fault that leaves no runtime behind.
      await expectLater(call, throwsA(isA<PluginFault>()));
      await exited;
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.workerIsolate, isNull);
    });
  });

  group('isolation', () {
    test('two plugins loaded at once do not share globals', () async {
      final a = _runtime('''
        globalThis.shared = 42;
        Object.prototype.polluted = true;
        async function search() { return { shared: globalThis.shared }; }
        async function getDetails() {}
      ''');
      final b = _runtime('''
        async function search() {
          return { shared: typeof globalThis.shared, polluted: 'polluted' in {} };
        }
        async function getDetails() {}
      ''');
      await Future.wait([a.load(), b.load()]);
      expect(a.workerIsolate, isNot(same(b.workerIsolate)));
      expect(await a.call('search'), {'shared': 42});
      expect(await b.call('search'), {
        'shared': 'undefined',
        'polluted': false,
      });
    });
  });

  group('no leaks', () {
    test(
      'every exit path frees the native runtime and ends the isolate',
      () async {
        for (var i = 0; i < 5; i++) {
          final rt = _runtime(_okSearch);
          await rt.load();
          final exited = _exitOf(rt.workerIsolate!);
          expect(
            await (i.isEven ? rt.unload() : rt.dispose()),
            isTrue,
            reason: 'golpo_qjs_sandbox_free returned OK',
          );
          await exited;
        }
      },
    );
  });
}
