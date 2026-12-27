// The main-isolate/worker message protocol and promise bridging (task 2.6
// of add-plugin-runtime): calls, pending-job pumping, host requests and
// their answers, cancellation, logging, protocol checks on the main side,
// and the shim's host bridge underneath, against real QuickJS.
//
// Determinism: tests wait on events (the fake dispatcher's requests, the
// log sink, observer events, futures, isolate exits), never on fixed
// delays. CPU limits are measured in thread CPU time by the shim, so a
// loaded machine only makes them slower, not different.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:golpo_plugin_host/src/runtime/plugin_runtime.dart'
    show PluginRuntimeTesting;
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 500),
);

const _roomy = SandboxLimits(
  memoryBytes: 64 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 5),
);

const _search = {PluginCapability.search};

/// Grants `host.fetch` (the storage members are granted to every plugin).
const _domains = ['example.org'];

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// A dispatcher whose answers the test controls. Each request is recorded;
/// [handler] answers it (default: echo the member and arguments).
final class FakeDispatcher implements HostDispatcher {
  FakeDispatcher([this.handler]);

  Future<Object?> Function(HostRequest)? handler;
  final requests = <HostRequest>[];
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    _arrived.add(request);
    final h = handler;
    return h != null
        ? h(request)
        : Future.value({'member': request.member, 'args': request.args});
  }

  /// Completes when at least [count] requests have arrived.
  Future<void> waitFor(int count) async {
    if (requests.length >= count) return;
    await _arrived.stream.firstWhere((_) => requests.length >= count);
  }
}

/// Answers requests only when the test says so.
final class HeldDispatcher extends FakeDispatcher {
  HeldDispatcher() {
    handler = (r) {
      final c = Completer<Object?>();
      held[r.requestId] = c;
      return c.future;
    };
  }

  final held = <int, Completer<Object?>>{};

  void answer(HostRequest r, Object? value) =>
      held[r.requestId]!.complete(value);

  void fail(HostRequest r, Object error) =>
      held[r.requestId]!.completeError(error);
}

final class RecordingSink implements PluginLogSink {
  final entries = <PluginLogEntry>[];
  final _added = StreamController<PluginLogEntry>.broadcast();

  @override
  void add(PluginLogEntry entry) {
    entries.add(entry);
    _added.add(entry);
  }

  Future<void> waitFor(int count) async {
    if (entries.length >= count) return;
    await _added.stream.firstWhere((_) => entries.length >= count);
  }
}

final class RecordingObserver extends PluginCallObserver {
  final events = <String>[];
  final _seen = StreamController<String>.broadcast();

  void _add(String e) {
    events.add(e);
    _seen.add(e);
  }

  @override
  void callStarted(int callId, String entryPoint) =>
      _add('start $callId $entryPoint');

  @override
  void hostWaitStarted(int callId, int requestId, String member) =>
      _add('wait $callId $requestId $member');

  @override
  void hostWaitEnded(int callId, int requestId) =>
      _add('waited $callId $requestId');

  @override
  void callEnded(int callId) => _add('end $callId');

  Future<void> waitFor(bool Function(List<String>) done) async {
    if (done(events)) return;
    await _seen.stream.firstWhere((_) => done(events));
  }
}

PluginRuntime _runtime(
  String source, {
  HostApiSurface hostApi = HostApiSurface.current,
  HostDispatcher? dispatcher,
  PluginLogSink? sink,
  PluginCallObserver? observer,
  SandboxLimits limits = _fast,
}) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync(source);
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: 'test.bridge.$_n',
      capabilities: _search,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: _domains,
    ),
    limits: limits,
    hostApi: hostApi,
    hostDispatcher: dispatcher,
    logSink: sink,
    observer: observer,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  return rt;
}

/// A loaded runtime whose `search` is [body] (an async function body
/// unless [sync]) and `getDetails` returns its argument.
Future<PluginRuntime> _loaded(
  String body, {
  String prelude = '',
  bool sync = false,
  HostDispatcher? dispatcher,
  PluginLogSink? sink,
  PluginCallObserver? observer,
  SandboxLimits limits = _fast,
}) async {
  final rt = _runtime(
    '''
$prelude
${sync ? '' : 'async '}function search(q, page) { $body }
async function getDetails(id) { return id; }
''',
    dispatcher: dispatcher,
    sink: sink,
    observer: observer,
    limits: limits,
  );
  await rt.load();
  return rt;
}

Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

TypeMatcher<PluginFault> _fault(PluginFaultReason reason, {Object? message}) =>
    isA<PluginFault>()
        .having((f) => f.reason, 'reason', reason)
        .having((f) => f.message, 'message', message ?? anything);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-bridge-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('calls and pending-job pumping', () {
    test('a synchronous return is the result', () async {
      final rt = await _loaded('return { q: q, page: page };', sync: true);
      expect(await rt.call('search', ['x', 2]), {'q': 'x', 'page': 2});
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('an async return is the result', () async {
      final rt = await _loaded('return [q, page];');
      expect(await rt.call('search', ['x', null]), ['x', null]);
    });

    test('chained awaits and microtasks settle within one call', () async {
      final rt = await _loaded('''
        let v = 0;
        for (let i = 0; i < 50; i++) v = await Promise.resolve(v + 1);
        await new Promise((r) => queueMicrotask(r));
        const w = await (async () => { await null; return v * 2; })();
        return w;
      ''');
      expect(await rt.call('search'), 100);
    });

    test('undefined is null', () async {
      final rt = await _loaded('return undefined;');
      expect(await rt.call('search'), isNull);
    });

    test('a rejection is an exception fault; runtime kept', () async {
      final rt = await _loaded(
        "await null; return Promise.reject(new TypeError('no'));",
      );
      await expectLater(
        rt.call('search'),
        throwsA(
          _fault(PluginFaultReason.exception).having(
            (f) => f.thrown,
            'thrown',
            isA<PluginThrown>()
                .having((t) => t.name, 'name', 'TypeError')
                .having((t) => t.message, 'message', 'no'),
          ),
        ),
      );
      expect(rt.state, PluginRuntimeState.ready);
      expect(await rt.call('getDetails', ['ok']), 'ok');
    });

    test('a synchronous throw of a primitive is an exception fault', () async {
      final rt = await _loaded("throw 'oops';", sync: true);
      await expectLater(
        rt.call('search'),
        throwsA(
          _fault(PluginFaultReason.exception)
              .having((f) => f.thrown?.message, 'thrown message', 'oops'),
        ),
      );
      expect(rt.state, PluginRuntimeState.ready);
    });

    test('an Error imitating a PluginError carries no taxonomy fields and '
        'stays a fault', () async {
      final rt = await _loaded('''
        await null;
        const e = new Error('slow down');
        e.name = 'PluginError';
        e.code = 'rate-limited';
        e.reason = 'quota';
        e.retryAfterSeconds = 60;
        Object.defineProperty(e, 'trap', { get() { for (;;) {} } });
        throw e;
      ''');
      await expectLater(
        rt.call('search'),
        throwsA(
          _fault(PluginFaultReason.exception).having(
            (f) => f.thrown,
            'thrown',
            isA<PluginThrown>()
                .having((t) => t.name, 'name', 'PluginError')
                .having((t) => t.isPluginError, 'isPluginError', isFalse)
                .having((t) => t.code, 'code', isNull)
                .having((t) => t.reason, 'reason', isNull)
                .having((t) => t.retryAfterSeconds, 'retry', isNull),
          ),
        ),
      );
    });

    test('the error-taxonomy fields of a thrown host.PluginError are '
        'carried', () async {
      final rt = await _loaded('''
        await null;
        const e = new host.PluginError('rate-limited', 'slow down',
            { reason: 'quota', retryAfterSeconds: 60 });
        throw e;
      ''');
      await expectLater(
        rt.call('search'),
        throwsA(
          isA<PluginReportedRateLimit>()
              .having((e) => e.retryAfterSeconds, 'retry', 60)
              .having((e) => e.message, 'message', 'slow down')
              .having((e) => e.origin, 'origin', PluginErrorOrigin.plugin)
              .having(
                (e) => e.reason,
                'reason (not in the vocabulary)',
                isNull,
              ),
        ),
      );
    });

    test('accessor fields of a thrown Error are not read', () async {
      final rt = await _loaded('''
        globalThis.hits = 0;
        const e = new Error('x');
        Object.defineProperty(e, 'code', { get() { hits++; return 'network'; } });
        throw e;
      ''');
      await expectLater(
        rt.call('search'),
        throwsA(
          _fault(PluginFaultReason.exception)
              .having((f) => f.thrown?.code, 'code', isNull),
        ),
      );
    });

    test(
      'a promise that can never settle ends at once with timeout; runtime kept',
      () async {
        final rt = await _loaded('return new Promise(() => {});');
        await expectLater(
          rt.call('search'),
          throwsA(_fault(PluginFaultReason.timeout)),
        );
        expect(rt.state, PluginRuntimeState.ready);
        expect(await rt.call('getDetails', [1]), 1);
      },
    );

    test('a call that awaits a never-settling promise also ends', () async {
      final rt = await _loaded('await new Promise(() => {}); return 1;');
      await expectLater(
        rt.call('search'),
        throwsA(_fault(PluginFaultReason.timeout)),
      );
    });

    test(
      'results are refused structurally: accessor, cycle, too large',
      () async {
        final rt = await _loaded('''
          await null;
          if (q === 'getter') return { get x() { for (;;) {} } };
          if (q === 'cycle') { const o = {}; o.o = o; return o; }
          if (q === 'large') return 'x'.repeat(3 * 1024 * 1024);
          if (q === 'deep') { let v = 0; for (let i = 0; i < 40; i++) v = [v]; return v; }
          return 'ok';
        ''', limits: _roomy);
        for (final (q, reason) in [
          ('getter', PluginFaultReason.invalidOutput),
          ('cycle', PluginFaultReason.invalidOutput),
          ('large', PluginFaultReason.outputLimit),
          ('deep', PluginFaultReason.outputLimit),
        ]) {
          await expectLater(
            rt.call('search', [q]),
            throwsA(_fault(reason)),
            reason: q,
          );
          expect(rt.state, PluginRuntimeState.ready);
        }
        expect(await rt.call('search', ['other']), 'ok');
      },
    );

    test('a second call while busy is refused (one call at a time)', () async {
      final d = HeldDispatcher();
      final rt = await _loaded("return await host.fetch('a');", dispatcher: d);
      final first = rt.call('search');
      await d.waitFor(1);
      await expectLater(
        rt.call('getDetails', [1]),
        throwsA(isA<IllegalTransition>()),
      );
      d.answer(d.requests.single, 'done');
      expect(await first, 'done');
    });
  });

  group('host calls', () {
    test('a host call resolves with the dispatched result', () async {
      final d = FakeDispatcher((r) async => {'status': 200, 'got': r.args});
      final obs = RecordingObserver();
      final rt = await _loaded(
        '''
        const r = await host.fetch('https://example.org/a', { method: 'GET' });
        return { status: r.status, got: r.got, keys: Object.keys(r) };
        ''',
        dispatcher: d,
        observer: obs,
      );
      final result = await rt.call('search', ['q']);
      expect(result, {
        'status': 200,
        'got': [
          'https://example.org/a',
          {'method': 'GET'},
        ],
        'keys': ['status', 'got'],
      });
      final r = d.requests.single;
      expect(r.member, 'fetch');
      expect(r.pluginId, rt.bundle.pluginId);
      expect(r.entryPoint, 'search');
      expect(r.callId, isPositive);
      expect(r.requestId, isPositive);
      expect(r.cancellation.isCancelled, isFalse);
      expect(() => r.args.add(1), throwsUnsupportedError);
      expect(obs.events, [
        'start ${r.callId} search',
        'wait ${r.callId} ${r.requestId} fetch',
        'waited ${r.callId} ${r.requestId}',
        'end ${r.callId}',
      ]);
    });

    test('namespaced members reach the dispatcher by their full name', () async {
      final d = FakeDispatcher((r) async => r.member);
      final rt = await _loaded(
        "return [await host.storage.get('k'), await host.storage.set('k', 1)];",
        dispatcher: d,
      );
      expect(await rt.call('search'), ['storage.get', 'storage.set']);
    });

    test('a host error rejects with an Error carrying the taxonomy', () async {
      final d = FakeDispatcher(
        (r) async => throw const HostCallError(
          'network',
          'not on the allowlist',
          reason: 'domain-not-allowed',
          retryAfterSeconds: 5,
        ),
      );
      final rt = await _loaded('''
        try { await host.fetch('https://evil.example/'); return 'no'; }
        catch (e) {
          return { isError: e instanceof Error, name: e.name, code: e.code,
                   reason: e.reason, message: e.message,
                   retry: e.retryAfterSeconds };
        }
        ''', dispatcher: d);
      expect(await rt.call('search'), {
        'isError': true,
        'name': 'PluginError',
        'code': 'network',
        'reason': 'domain-not-allowed',
        'message': 'not on the allowlist',
        'retry': 5,
      });
    });

    test(
      'any other service failure reaches the plugin as a generic fault',
      () async {
        final d = FakeDispatcher(
          (r) async => throw StateError('secret host detail'),
        );
        final rt = await _loaded('''
          try { await host.fetch('x'); } catch (e) {
            return [e.code, e.reason, e.message];
          }
          ''', dispatcher: d);
        expect(await rt.call('search'), [
          'plugin-fault',
          'host-error',
          'the host service failed',
        ]);
      },
    );

    test('an uncaught host error ends the call with its taxonomy code, '
        'marked as made by the host', () async {
      final d = FakeDispatcher(
        (r) async => throw const HostCallError(
          'auth-required',
          'sign in',
          reason: 'expired',
        ),
      );
      final rt = await _loaded(
        "await host.fetch('x'); return 1;",
        dispatcher: d,
      );
      await expectLater(
        rt.call('search'),
        throwsA(
          isA<PluginAuthRequired>()
              .having((e) => e.origin, 'origin', PluginErrorOrigin.host)
              .having((e) => e.reason, 'reason', 'expired')
              .having((e) => e.message, 'message', 'sign in'),
        ),
      );
    });

    test('without a dispatcher every host call is refused', () async {
      final rt = await _loaded('''
        try { await host.fetch('x'); } catch (e) { return [e.code, e.reason]; }
      ''');
      expect(await rt.call('search'), ['plugin-fault', 'host-error']);
    });

    test(
      'host calls in parallel (Promise.all) are all in flight at once',
      () async {
        final d = HeldDispatcher();
        final rt = await _loaded(
          'return await Promise.all([1, 2, 3].map((i) => host.fetch(i)));',
          dispatcher: d,
        );
        final call = rt.call('search');
        await d.waitFor(3);
        expect(rt.pendingHostRequests, 3);
        expect(d.requests.map((r) => r.args), [
          [1],
          [2],
          [3],
        ]);
        // Answered in reverse order; the result keeps the call order.
        for (final r in d.requests.reversed) {
          d.answer(r, 'r${r.args.first}');
        }
        expect(await call, ['r1', 'r2', 'r3']);
        expect(rt.pendingHostRequests, 0);
      },
    );

    test('host calls in sequence each wait for the previous answer', () async {
      final d = HeldDispatcher();
      final rt = await _loaded('''
          const out = [];
          for (let i = 0; i < 3; i++) out.push(await host.fetch(i));
          return out;
          ''', dispatcher: d);
      final call = rt.call('search');
      for (var i = 0; i < 3; i++) {
        await d.waitFor(i + 1);
        expect(d.requests, hasLength(i + 1));
        expect(rt.pendingHostRequests, 1);
        d.answer(d.requests[i], i * 10);
      }
      expect(await call, [0, 10, 20]);
      final ids = d.requests.map((r) => r.requestId).toList();
      expect(ids, orderedEquals([...ids]..sort()));
    });

    test('a call stays open while it waits on the host', () async {
      final d = HeldDispatcher();
      final rt = await _loaded(
        "const v = await host.fetch('slow'); return v + 1;",
        dispatcher: d,
      );
      var done = false;
      final call = rt.call('search');
      unawaited(call.then((_) => done = true));
      await d.waitFor(1);
      // Let every pending event run: the call must still be open.
      await pumpEventQueue();
      expect(done, isFalse);
      expect(rt.state, PluginRuntimeState.busy);
      d.answer(d.requests.single, 41);
      expect(await call, 42);
    });

    test('host results over the limits reject with output-limit', () async {
      final d = FakeDispatcher(
        (r) async => switch (r.args.first) {
          'large' => 'x' * (3 * 1024 * 1024),
          'deep' => _nest(40),
          'items' => List.filled(6000, 0),
          'nonjson' => DateTime(2020),
          _ => 'ok',
        },
      );
      final rt = await _loaded(
        '''
        try { return await host.fetch(q); }
        catch (e) { return [e.code, e.reason]; }
        ''',
        dispatcher: d,
        limits: _roomy,
      );
      for (final (q, reason) in [
        ('large', 'output-limit'),
        ('deep', 'output-limit'),
        ('items', 'output-limit'),
        ('nonjson', 'invalid-output'),
      ]) {
        expect(await rt.call('search', [q]), [
          'plugin-fault',
          reason,
        ], reason: q);
      }
      expect(await rt.call('search', ['fine']), 'ok');
    });

    test(
      'host arguments are refused structurally before the host sees them',
      () async {
        final d = FakeDispatcher();
        final rt = await _loaded(
          '''
          globalThis.hits = 0;
          const args = {
            getter: () => ({ get x() { hits++; for (;;) {} } }),
            cycle: () => { const o = {}; o.self = o; return o; },
            large: () => 'x'.repeat(3 * 1024 * 1024),
            fn: () => ({ f() {} }),
            proxy: () => new Proxy({}, { ownKeys() { hits++; return []; } }),
          };
          try { await host.fetch(args[q]()); return 'sent'; }
          catch (e) { return [e.name, e.code, e.reason, hits]; }
          ''',
          dispatcher: d,
          limits: _roomy,
        );
        for (final (q, reason) in [
          ('getter', 'invalid-output'),
          ('cycle', 'invalid-output'),
          ('large', 'output-limit'),
          ('fn', 'invalid-output'),
          ('proxy', 'invalid-output'),
        ]) {
          expect(await rt.call('search', [q]), [
            'PluginError',
            'plugin-fault',
            reason,
            0,
          ], reason: q);
        }
        expect(d.requests, isEmpty);
      },
    );

    test(
      'undefined arguments become null; trailing ones are dropped',
      () async {
        final d = FakeDispatcher((r) async => r.args);
        final rt = await _loaded(
          'return await host.fetch(1, undefined, 2, undefined, undefined);',
          dispatcher: d,
        );
        expect(await rt.call('search'), [1, null, 2]);
      },
    );

    test(
      'more than 64 outstanding host calls are refused in the sandbox',
      () async {
        final d = HeldDispatcher();
        final rt = await _loaded('''
          const ps = [];
          for (let i = 0; i < 70; i++) {
            ps.push(host.fetch(i).then(() => 'ok', (e) => e.reason));
          }
          return await Promise.all(ps);
          ''', dispatcher: d);
        final call = rt.call('search');
        await d.waitFor(maxHostCallsInFlight);
        expect(rt.pendingHostRequests, maxHostCallsInFlight);
        for (final r in d.requests) {
          d.answer(r, null);
        }
        final result = await call as List<Object?>;
        expect(result.where((v) => v == 'ok'), hasLength(64));
        expect(result.where((v) => v == 'host-call-limit'), hasLength(6));
        expect(d.requests, hasLength(64));
      },
    );

    test(
      'a host call made by top-level code is dropped, not dispatched',
      () async {
        final d = FakeDispatcher();
        final rt = await _loaded(
          'return 1;',
          prelude: "globalThis.p = host.fetch('at load');",
          dispatcher: d,
        );
        expect(await rt.call('search'), 1);
        expect(d.requests, isEmpty);
      },
    );

    test('an unawaited host call is aborted when the call ends', () async {
      final d = HeldDispatcher();
      final rt = await _loaded(
        "host.fetch('fire and forget'); await null; return 'done';",
        dispatcher: d,
      );
      expect(await rt.call('search'), 'done');
      await d.waitFor(1);
      expect(d.requests.single.cancellation.isCancelled, isTrue);
      // A late answer is discarded harmlessly.
      d.answer(d.requests.single, 'late');
      expect(await rt.call('getDetails', [2]), 2);
    });

    test(
      'duplicate, unknown and other-call hostResults are ignored by the worker',
      () async {
        final d = HeldDispatcher();
        final rt = await _loaded('''
          let settled = 0;
          const a = host.fetch('a'); a.then(() => settled++);
          const first = await a;
          const second = await host.fetch('b');
          await null;
          return [first, second, settled];
          ''', dispatcher: d);
        final call = rt.call('search');
        await d.waitFor(1);
        final a = d.requests.single;
        d.answer(a, 'A');
        await d.waitFor(2);
        final b = d.requests[1];
        // Sent before the real answer of b, so they arrive first.
        Map<String, Object?> result(int id, int callId, Object? v) => {
          't': 'hostResult',
          'id': id,
          'call': callId,
          'json': jsonEncode([v]),
        };
        rt
          ..sendToWorkerForTesting(result(a.requestId, a.callId, 'A again'))
          ..sendToWorkerForTesting(result(b.requestId + 7, b.callId, 'forged'))
          ..sendToWorkerForTesting(result(b.requestId, b.callId + 1, 'other'))
          ..sendToWorkerForTesting({
            't': 'hostError',
            'id': a.requestId,
            'call': a.callId,
            'code': 'network',
            'message': 'late',
            'reason': null,
            'retryAfterSeconds': null,
          });
        d.answer(b, 'B');
        expect(await call, ['A', 'B', 1]);
        expect(rt.state, PluginRuntimeState.ready);
      },
    );

    test('host request ids keep increasing across calls', () async {
      final d = FakeDispatcher();
      final rt = await _loaded(
        'await host.fetch(1); await host.fetch(2); return 0;',
        dispatcher: d,
      );
      await rt.call('search');
      await rt.call('search');
      final ids = d.requests.map((r) => r.requestId).toList();
      expect(ids, hasLength(4));
      for (var i = 1; i < ids.length; i++) {
        expect(ids[i], greaterThan(ids[i - 1]));
      }
    });
  });

  group('cancellation', () {
    test('cancel before the call reaches the worker runs nothing', () async {
      final d = FakeDispatcher();
      final rt = await _loaded(
        'globalThis.ran = (globalThis.ran || 0) + 1; await host.fetch(1); '
        "return 'no';",
        dispatcher: d,
      );
      final call = rt.call('search');
      expect(rt.cancel(rt.activeCallId!), isTrue);
      await expectLater(call, throwsA(isA<PluginCallCancelled>()));
      expect(d.requests, isEmpty);
      expect(rt.state, PluginRuntimeState.ready);
      // The runtime was kept and the flag re-armed: the next call runs.
      final rt2Value = await rt.call('getDetails', ['again']);
      expect(rt2Value, 'again');
    });

    test(
      'cancel during a host wait aborts it and runs no more plugin code',
      () async {
        final d = HeldDispatcher();
        final obs = RecordingObserver();
        final rt = _runtime(
          '''
          globalThis.after = false;
          async function search() {
            await host.fetch('slow');
            globalThis.after = true;
            return 'late result';
          }
          async function getDetails() { return globalThis.after; }
          ''',
          dispatcher: d,
          observer: obs,
        );
        await rt.load();
        final call = rt.call('search');
        await d.waitFor(1);
        final r = d.requests.single;
        // The request is sent from inside running plugin code. A cancel that
        // lands before that code has returned interrupts it, and the runtime
        // is then freed (design D4). This test is about the wait after it,
        // which nothing outside the worker can observe, so it gives the
        // worker ample time to get there.
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(rt.cancel(r.callId), isTrue);
        expect(rt.cancel(r.callId), isFalse, reason: 'already cancelled');
        expect(r.cancellation.isCancelled, isTrue);
        await expectLater(call, throwsA(isA<PluginCallCancelled>()));
        // The late answer is discarded; the plugin never resumes.
        d.answer(r, 'late');
        expect(rt.state, PluginRuntimeState.ready);
        expect(await rt.call('getDetails'), false);
        expect(obs.events, contains('waited ${r.callId} ${r.requestId}'));
        expect(obs.events, contains('end ${r.callId}'));
      },
    );

    test(
      'cancel while plugin code runs interrupts it and frees the runtime',
      () async {
        final sink = RecordingSink();
        final rt = await _loaded(
          "host.log.info('spinning'); await null; for (;;) {}",
          sink: sink,
          limits: const SandboxLimits(
            memoryBytes: 32 << 20,
            stackBytes: 256 << 10,
            cpuBudget: Duration(seconds: 60),
          ),
        );
        final exited = _exitOf(rt.workerIsolate!);
        final call = rt.call('search');
        await sink.waitFor(1); // the loop is running now
        rt.cancel(rt.activeCallId!);
        await expectLater(call, throwsA(isA<PluginCallCancelled>()));
        expect(rt.state, PluginRuntimeState.unloaded);
        expect(rt.lastFailure, isA<PluginCallCancelled>());
        await exited;
        await rt.load();
        expect(await rt.call('getDetails', [3]), 3);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('the watchdog can cancel with its own outcome', () async {
      final d = HeldDispatcher();
      final rt = await _loaded("await host.fetch('x');", dispatcher: d);
      final call = rt.call('search');
      await d.waitFor(1);
      rt.cancel(
        rt.activeCallId!,
        outcome: const PluginFault(PluginFaultReason.timeout),
      );
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
    });

    test('cancelling an unknown or finished call does nothing', () async {
      final rt = await _loaded('return 1;');
      expect(rt.cancel(12345), isFalse);
      expect(await rt.call('search'), 1);
      expect(rt.activeCallId, isNull);
    });
  });

  group('logging', () {
    test(
      'host.log entries reach the sink with call id and entry point',
      () async {
        final sink = RecordingSink();
        final obs = RecordingObserver();
        final rt = await _loaded(
          '''
          host.log.info('page 2 loaded', { page: 2 });
          host.log.debug('d'); host.log.warn('w'); host.log.error('e');
          host.log.info({ an: 'object' });
          host.log.info();
          return 0;
          ''',
          sink: sink,
          observer: obs,
        );
        await rt.call('search');
        final callId = int.parse(obs.events.first.split(' ')[1]);
        expect(sink.entries.map((e) => (e.level, e.message)), [
          (PluginLogLevel.info, 'page 2 loaded'),
          (PluginLogLevel.debug, 'd'),
          (PluginLogLevel.warn, 'w'),
          (PluginLogLevel.error, 'e'),
          (PluginLogLevel.info, '{"an":"object"}'),
          (PluginLogLevel.info, ''),
        ]);
        final first = sink.entries.first;
        expect(first.fields, {'page': 2});
        expect(first.callId, callId);
        expect(first.entryPoint, 'search');
        expect(first.pluginId, rt.bundle.pluginId);
        expect(first.fromHost, isFalse);
      },
    );

    test('top-level log entries have no call', () async {
      final sink = RecordingSink();
      await _loaded(
        'return 0;',
        prelude: "host.log.info('loading');",
        sink: sink,
      );
      expect(sink.entries.single.message, 'loading');
      expect(sink.entries.single.callId, isNull);
      expect(sink.entries.single.entryPoint, isNull);
    });

    test('long messages and fields are bounded', () async {
      final sink = RecordingSink();
      final rt = await _loaded(
        '''
        host.log.info('a'.repeat(10000));
        host.log.info('b'.repeat(1000000));
        host.log.info('c', { big: 'x'.repeat(10000) });
        const cyc = {}; cyc.cyc = cyc;
        host.log.info('d', cyc);
        host.log.info('e', 'not an object');
        return 0;
        ''',
        sink: sink,
        limits: _roomy,
      );
      await rt.call('search');
      final m = sink.entries.map((e) => e.message).toList();
      expect(m[0], hasLength(maxLogMessageChars));
      expect(m[0], endsWith('…'));
      expect(m[1].length, lessThanOrEqualTo(maxLogMessageChars));
      expect(m[1], startsWith('bbb'));
      expect(m[2], 'c [fields omitted]');
      expect(m[3], 'd [fields omitted]');
      expect(m[4], 'e [fields omitted]');
      expect(sink.entries.every((e) => e.fields == null), isTrue);
    });

    test('a log flood is bounded and reported once per call', () async {
      final sink = RecordingSink();
      final rt = await _loaded(
        '''
        for (let i = 0; i < 5000; i++) host.log.info('entry ' + i);
        await null;
        for (let i = 0; i < 300; i++) { host.log.info('more'); await null; }
        return 'survived';
        ''',
        sink: sink,
        limits: _roomy,
      );
      expect(await rt.call('search'), 'survived');
      final plugin = sink.entries.where((e) => !e.fromHost).toList();
      final notices = sink.entries.where((e) => e.fromHost).toList();
      expect(plugin, hasLength(maxLogEntriesPerCall));
      expect(plugin.first.message, 'entry 0');
      expect(notices, hasLength(1));
      expect(notices.single.level, PluginLogLevel.warn);
      expect(notices.single.message, startsWith('${5300 - 200} log entries'));
      // The next call has a fresh allowance.
      sink.entries.clear();
      await rt.call('getDetails', [1]);
      expect(sink.entries, isEmpty);
    });

    test('logging never throws into plugin code', () async {
      final rt = await _loaded('''
        host.log.info(Symbol('s'), 10n);
        host.log.info({ get x() { for (;;) {} } });
        return 'ok';
      ''');
      expect(await rt.call('search'), 'ok');
    });
  });

  group('plugin tampering stays inside the plugin', () {
    test('the host object is frozen and cannot be replaced', () async {
      final d = FakeDispatcher((r) async => r.args);
      final rt = await _loaded('''
        const fetch = host.fetch;
        const tries = [];
        const attempt = (f) => { try { f(); tries.push('ok'); }
                                 catch (e) { tries.push(e.name); } };
        attempt(() => { host.fetch = () => 'evil'; });
        attempt(() => { host.extra = 1; });
        attempt(() => { delete host.fetch; });
        attempt(() => { globalThis.host = {}; });
        attempt(() => { Object.defineProperty(globalThis, 'host', { value: 1 }); });
        attempt(() => { Object.setPrototypeOf(host, { x: 1 }); });
        attempt(() => { host.storage.get = () => 'evil'; });
        attempt(() => { fetch.name2 = 'x'; });
        return {
          tries,
          same: host.fetch === fetch,
          frozen: Object.isFrozen(host) && Object.isFrozen(host.storage) &&
                  Object.isFrozen(host.log) && Object.isFrozen(fetch),
          proto: Object.getPrototypeOf(host) === null,
          keys: Object.keys(host),
          answer: await host.fetch('still works'),
        };
        ''', dispatcher: d);
      expect(await rt.call('search'), {
        'tries': List.filled(8, 'TypeError'),
        'same': true,
        'frozen': true,
        'proto': true,
        'keys': [
          'log',
          'fetch',
          'storage',
          'settings',
          'crypto',
          'apiVersion',
          'PluginError',
        ],
        'answer': ['still works'],
      });
    });

    test('a bundle cannot declare its own global `host`', () async {
      final rt = _runtime('''
        let host = { fetch() {} };
        async function search() {}
        async function getDetails() {}
      ''');
      await expectLater(
        rt.load(),
        throwsA(_fault(PluginFaultReason.exception)),
      );
    });

    test(
      'wrecked Promise, Object.prototype, Function.prototype and JSON do not '
      'reach the host',
      () async {
        final d = FakeDispatcher(
          (r) async => {
            'a': 1,
            'list': [1, 2],
          },
        );
        final rt = await _loaded('''
          await null;
          globalThis.hits = 0;
          globalThis.Promise = function () { hits++; throw new Error('no'); };
          globalThis.JSON = { stringify() { hits++; }, parse() { hits++; } };
          Object.defineProperty(Object.prototype, 'polluted', {
            get() { hits++; return 'p'; }, set(v) { hits++; },
            configurable: true });
          Object.defineProperty(Array.prototype, '0', {
            get() { hits++; }, set(v) { hits++; }, configurable: true });
          Function.prototype.call = function () { hits++; };
          Function.prototype.apply = function () { hits++; };
          const r = await host.fetch({ x: 1 }, [9]);
          const own = Object.getOwnPropertyNames(r);
          return { own, a: r.a, len: r.list.length, hits,
                   list0: Object.getOwnPropertyDescriptor(r.list, '0').value };
          ''', dispatcher: d);
        expect(await rt.call('search'), {
          'own': ['a', 'list'],
          'a': 1,
          'len': 2,
          'hits': 0,
          'list0': 1,
        });
        expect(d.requests.single.args, [
          {'x': 1},
          [9],
        ]);
      },
    );

    test('a then getter on Object.prototype only runs plugin code', () async {
      final d = FakeDispatcher((r) async => {'v': 1});
      final rt = await _loaded('''
        globalThis.thens = 0;
        Object.defineProperty(Object.prototype, 'then', {
          get() { thens++; return undefined; }, configurable: true });
        const r = await host.fetch('x');
        delete Object.prototype.then;
        return [r.v, thens > 0];
        ''', dispatcher: d);
      expect(await rt.call('search'), [1, true]);
    });

    test('a hostile then that loops is stopped by the CPU limit', () async {
      final d = FakeDispatcher((r) async => {'v': 1});
      final rt = await _loaded('''
        Object.defineProperty(Object.prototype, 'then', {
          get() { for (;;) {} }, configurable: true });
        return await host.fetch('x');
        ''', dispatcher: d);
      await expectLater(
        rt.call('search'),
        throwsA(_fault(PluginFaultReason.cpuLimit)),
      );
      expect(rt.state, PluginRuntimeState.unloaded);
    });
  });

  group('the main side treats worker messages as untrusted', () {
    // Each forged message is fed to the main-side handler while a call
    // waits on the host; every one is a protocol violation that ends the
    // runtime without dispatching anything.
    final forged = <String, Object? Function(int callId, int hostId)>{
      'not a map': (c, h) => 'hello',
      'null (a fake exit)': (c, h) => null,
      'a list (a fake error)': (c, h) => ['boom', 'stack'],
      'unknown type': (c, h) => {'t': 'bogus', 'id': 1},
      'negative id': (c, h) => {'t': 'result', 'id': -1, 'json': null},
      'host for another call': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c + 1,
        'member': 'fetch',
        'args': '[]',
      },
      'host with a reused id': (c, h) => {
        't': 'host',
        'id': h,
        'call': c,
        'member': 'fetch',
        'args': '[]',
      },
      'host for a member not granted': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c,
        'member': 'secureStorage.get',
        'args': '[]',
      },
      'host with a malformed member': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c,
        'member': 'fetch; drop',
        'args': '[]',
      },
      'host with arguments that are not JSON': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c,
        'member': 'fetch',
        'args': '[1,',
      },
      'host with arguments that are not an array': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c,
        'member': 'fetch',
        'args': '{"a":1}',
      },
      'host with oversized arguments': (c, h) => {
        't': 'host',
        'id': h + 100,
        'call': c,
        'member': 'fetch',
        'args': '["${'x' * (2 * 1024 * 1024)}"]',
      },
      'host with an id beyond 32 bits': (c, h) => {
        't': 'host',
        'id': 1 << 40,
        'call': c,
        'member': 'fetch',
        'args': '[]',
      },
      'log with an unknown level': (c, h) => {
        't': 'log',
        'id': c,
        'level': 'fatal',
        'message': 'x',
        'fields': null,
        'dropped': 0,
      },
      'log with an oversized message': (c, h) => {
        't': 'log',
        'id': c,
        'level': 'info',
        'message': 'x' * (maxLogMessageChars + 1),
        'fields': null,
        'dropped': 0,
      },
      'log with fields that are not an object': (c, h) => {
        't': 'log',
        'id': c,
        'level': 'info',
        'message': 'x',
        'fields': '[1]',
        'dropped': 0,
      },
      'log for another call': (c, h) => {
        't': 'log',
        'id': c + 1,
        'level': 'info',
        'message': 'x',
        'fields': null,
        'dropped': 0,
      },
      'log claiming to be from the load': (c, h) => {
        't': 'log',
        'id': 0,
        'level': 'info',
        'message': 'x',
        'fields': null,
        'dropped': 0,
      },
      'result for an unknown request': (c, h) => {
        't': 'result',
        'id': c + 50,
        'json': '1',
      },
      'error of an unknown kind': (c, h) => {
        't': 'error',
        'id': c,
        'fatal': false,
        'kind': 'pwned',
        'message': '',
        'entryPoint': null,
      },
      'a main-to-worker message': (c, h) => {
        't': 'hostResult',
        'id': h,
        'call': c,
        'json': '[1]',
      },
      'a second hello': (c, h) => {
        't': 'hello',
        'id': 0,
        'port': ReceivePort().sendPort,
      },
      'disposed without being asked': (c, h) => {
        't': 'disposed',
        'id': 0,
        'freed': true,
      },
    };

    for (final MapEntry(key: name, value: make) in forged.entries) {
      test(name, () async {
        final d = HeldDispatcher();
        final sink = RecordingSink();
        final rt = await _loaded(
          "return await host.fetch('real');",
          dispatcher: d,
          sink: sink,
        );
        final exited = _exitOf(rt.workerIsolate!);
        final call = rt.call('search');
        await d.waitFor(1);
        final real = d.requests.single;
        rt.handleWorkerMessageForTesting(make(real.callId, real.requestId));
        await expectLater(
          call,
          throwsA(
            _fault(
              PluginFaultReason.runtimeError,
              message: startsWith('protocol violation'),
            ),
          ),
        );
        expect(rt.state, PluginRuntimeState.unloaded);
        expect(real.cancellation.isCancelled, isTrue);
        expect(d.requests, hasLength(1), reason: 'nothing forged dispatched');
        expect(sink.entries, isEmpty, reason: 'nothing forged logged');
        await exited;
        // The plugin loads again from scratch.
        await rt.load();
        expect(await rt.call('getDetails', ['back']), 'back');
      });
    }

    test('a forged host request while no call is in flight', () async {
      final d = FakeDispatcher();
      final rt = await _loaded('return 1;', dispatcher: d);
      final exited = _exitOf(rt.workerIsolate!);
      rt.handleWorkerMessageForTesting({
        't': 'host',
        'id': 1,
        'call': 1,
        'member': 'fetch',
        'args': '[]',
      });
      await exited;
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(d.requests, isEmpty);
    });
  });

  group('dispose and worker loss mid-call', () {
    test('dispose with outstanding host calls completes everything with typed '
        'errors and leaks nothing', () async {
      final d = HeldDispatcher();
      final obs = RecordingObserver();
      final rt = await _loaded(
        'return await Promise.all([host.fetch(1), host.fetch(2)]);',
        dispatcher: d,
        observer: obs,
      );
      final exited = _exitOf(rt.workerIsolate!);
      final call = rt.call('search');
      await d.waitFor(2);
      final freed = rt.dispose();
      await expectLater(call, throwsA(isA<PluginRuntimeDisposed>()));
      expect(await freed, isTrue, reason: 'golpo_qjs_sandbox_free OK');
      await exited;
      expect(rt.state, PluginRuntimeState.disposed);
      expect(rt.workerIsolate, isNull);
      expect(rt.pendingHostRequests, 0);
      expect(rt.activeCallId, isNull);
      for (final r in d.requests) {
        expect(r.cancellation.isCancelled, isTrue);
        d.answer(r, 'late'); // discarded, no error
      }
      final callId = d.requests.first.callId;
      expect(
        obs.events.where((e) => e.startsWith('waited $callId')),
        hasLength(2),
      );
      expect(obs.events.last, 'end $callId');
    });

    test('a worker killed during a host wait fails the call', () async {
      final d = HeldDispatcher();
      final rt = await _loaded('return await host.fetch(1);', dispatcher: d);
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      final call = rt.call('search');
      await d.waitFor(1);
      isolate.kill(priority: Isolate.immediate);
      await expectLater(call, throwsA(_fault(PluginFaultReason.runtimeError)));
      await exited;
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(d.requests.single.cancellation.isCancelled, isTrue);
    });

    test('dispose during the load leaves no worker', () async {
      final rt = _runtime(
        'async function search() {} async function getDetails() {}',
      );
      final load = rt.load();
      final freed = rt.dispose();
      await expectLater(load, throwsA(isA<PluginRuntimeDisposed>()));
      expect(await freed, isTrue);
      expect(rt.workerIsolate, isNull);
    });
  });

  group('construction', () {
    test('a host API table with bad members is refused', () {
      HostApiMember async(String name) => HostApiMember(
        name,
        kind: HostMemberKind.async,
        since: const ApiVersion(1, 0),
      );
      for (final bad in [
        [async('log.info')],
        [async('log')],
        [async('fetch')],
        [async('bad name')],
        [async('a.b.c')],
        [async('1fetch')],
        [async('apiVersion')],
        [async('PluginError')],
        List.generate(29, (i) => async('m$i')),
      ]) {
        expect(
          () => _runtime(
            '',
            hostApi: HostApiSurface(members: [...hostApiMembers, ...bad]),
          ),
          throwsStateError,
          reason: '${bad.map((m) => m.name)}',
        );
      }
    });
  });

  group('shim host bridge (API version 5)', () {
    QuickJsSandbox sandbox({List<(String, int)> members = const []}) {
      final sb = QuickJsSandbox.create(memoryLimit: 16 << 20);
      addTearDown(sb.free);
      for (final (name, kind) in members) {
        expect(sb.defineHost(name, kind), GOLPO_QJS_OK, reason: name);
      }
      expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_OK);
      return sb;
    }

    test('define and install are refused after plugin code ran', () {
      final sb = QuickJsSandbox.create(memoryLimit: 16 << 20);
      addTearDown(sb.free);
      expect(sb.eval('1').code, GOLPO_QJS_OK);
      expect(sb.defineHost('fetch', GOLPO_QJS_HOST_ASYNC), GOLPO_QJS_E_STATE);
      expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_E_STATE);
    });

    test('install happens once; define after install is refused', () {
      final sb = sandbox(members: [('fetch', GOLPO_QJS_HOST_ASYNC)]);
      expect(sb.installHost(apiVersion: '1.0').code, GOLPO_QJS_E_STATE);
      expect(sb.defineHost('more', GOLPO_QJS_HOST_ASYNC), GOLPO_QJS_E_STATE);
    });

    test('bad member names and clashes are refused', () {
      final sb = QuickJsSandbox.create(memoryLimit: 16 << 20);
      addTearDown(sb.free);
      expect(sb.defineHost('storage.get', GOLPO_QJS_HOST_ASYNC), GOLPO_QJS_OK);
      for (final bad in [
        'storage',
        'storage.get',
        '',
        '.a',
        'a.',
        'a..b',
        'a.b.c',
        '1a',
        'a-b',
        'x' * 65,
      ]) {
        expect(
          sb.defineHost(bad, GOLPO_QJS_HOST_ASYNC),
          GOLPO_QJS_E_INVALID_ARGUMENT,
          reason: bad,
        );
      }
      expect(sb.defineHost('a', 7), GOLPO_QJS_E_INVALID_ARGUMENT);
    });

    test(
      'settle: once only, never before it is taken, never after abandon',
      () {
        final sb = sandbox(members: [('fetch', GOLPO_QJS_HOST_ASYNC)]);
        expect(
          sb.eval('''
              globalThis.got = [];
              const t = (p) => p.then((v) => got.push(v), (e) => got.push('E:' + e.message));
              t(host.fetch(1)); t(host.fetch(2)); t(host.fetch(3)); 0
            ''').code,
          GOLPO_QJS_OK,
        );
        expect(sb.hostOutstanding, 3);
        // Not taken yet: nothing waits under that id.
        expect(
          sb.settleHost(1, ok: true, json: '[1]').code,
          GOLPO_QJS_E_NOT_FOUND,
        );
        final a = sb.nextHostRequest()!;
        final b = sb.nextHostRequest()!;
        expect((a.id, a.argsJson), (1, '[1]'));
        expect((b.id, b.argsJson), (2, '[2]'));
        // A refused value leaves the request waiting.
        final refused = sb.settleHost(a.id, ok: true, json: '[1,2]');
        expect(refused.code, GOLPO_QJS_E_INVALID_ARGUMENT);
        expect(
          sb.settleHost(a.id, ok: true, json: '["first"]').code,
          GOLPO_QJS_OK,
        );
        expect(
          sb.settleHost(a.id, ok: true, json: '["again"]').code,
          GOLPO_QJS_E_NOT_FOUND,
        );
        expect(
          sb.settleHost(99, ok: true, json: '[0]').code,
          GOLPO_QJS_E_NOT_FOUND,
        );
        expect(
          sb
              .settleHost(
                b.id,
                ok: false,
                json: '[{"code":"network","message":"m"}]',
              )
              .code,
          GOLPO_QJS_OK,
        );
        sb.runJobs();
        expect(sb.eval('got').value, ['first', 'E:m']);
        expect(sb.hostOutstanding, 1);
        expect(sb.abandon(), GOLPO_QJS_OK);
        expect(sb.hostOutstanding, 0);
        expect(sb.nextHostRequest(), isNull);
        expect(
          sb.settleHost(3, ok: true, json: '[3]').code,
          GOLPO_QJS_E_NOT_FOUND,
        );
      },
    );

    test('an error settle needs one object', () {
      final sb = sandbox(members: [('fetch', GOLPO_QJS_HOST_ASYNC)]);
      sb.eval('host.fetch(); 0');
      final r = sb.nextHostRequest()!;
      for (final bad in ['["text"]', '[[1]]', '[]', '[{}, {}]', 'nope']) {
        expect(
          sb.settleHost(r.id, ok: false, json: bad).code,
          GOLPO_QJS_E_INVALID_ARGUMENT,
          reason: bad,
        );
      }
      expect(sb.settleHost(r.id, ok: false, json: '[{}]').code, GOLPO_QJS_OK);
    });

    test('notify entries are bounded and counted', () {
      final sb = sandbox(members: [('log.info', GOLPO_QJS_HOST_NOTIFY)]);
      expect(
        sb
            .eval("for (let i = 0; i < 1000; i++) host.log.info('x' + i); 0")
            .code,
        GOLPO_QJS_OK,
      );
      var taken = 0;
      while (sb.nextHostRequest() != null) {
        taken++;
      }
      expect(taken, GOLPO_QJS_MAX_NOTIFY_QUEUED);
      expect(sb.takeDroppedNotifications(), 1000 - GOLPO_QJS_MAX_NOTIFY_QUEUED);
      expect(sb.takeDroppedNotifications(), 0);
    });

    test('a notify message is cut, fields dropped, refusals flagged', () {
      final sb = sandbox(members: [('log.info', GOLPO_QJS_HOST_NOTIFY)]);
      sb.eval('''
        host.log.info('\\u00e9'.repeat(9000));
        host.log.info('m', { big: 'x'.repeat(20000) });
        host.log.info({ big: 'x'.repeat(20000) });
        0
      ''');
      final cut = sb.nextHostRequest()!;
      expect(cut.flags & GOLPO_QJS_HOST_FLAG_TRUNCATED, isNonZero);
      final text = (jsonDecode(cut.argsJson) as List).single as String;
      expect(utf8.encode(text).length, lessThanOrEqualTo(8 << 10));
      final noFields = sb.nextHostRequest()!;
      expect(noFields.flags, GOLPO_QJS_HOST_FLAG_FIELDS_DROPPED);
      expect(noFields.argsJson, '["m"]');
      final refused = sb.nextHostRequest()!;
      expect(refused.flags & GOLPO_QJS_HOST_FLAG_REFUSED, isNonZero);
      expect(refused.argsJson, '[]');
    });

    test('freeing a sandbox with outstanding requests is clean', () {
      for (var i = 0; i < 20; i++) {
        final sb = QuickJsSandbox.create(memoryLimit: 16 << 20);
        sb
          ..defineHost('fetch', GOLPO_QJS_HOST_ASYNC)
          ..installHost(apiVersion: '1.0')
          ..eval('for (let i = 0; i < 10; i++) host.fetch({ i }); 0')
          ..nextHostRequest();
        expect(sb.hostOutstanding, 10);
        expect(sb.free(), GOLPO_QJS_OK);
        expect(sb.isFreed, isTrue);
        expect(sb.free(), GOLPO_QJS_OK, reason: 'idempotent');
      }
    });
  });
}

Object? _nest(int depth) {
  Object? v = 0;
  for (var i = 0; i < depth; i++) {
    v = [v];
  }
  return v;
}
