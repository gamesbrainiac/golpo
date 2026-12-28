// Resource-abuse security tests (task 2.13 of add-plugin-runtime): hostile
// plugin bundles (`test/fixtures/hostile/abuse-*.js`) installed and driven
// through the [PluginScheduler] the way the app drives plugins, against real
// QuickJS in real worker isolates.
//
// Every abuse is checked for: the exact typed error and fault reason the
// plugin-sandbox spec requires; that it ends without the wall-clock deadline
// (the injected clock never moves unless a test advances it) or exactly at
// that deadline; that the runtime is discarded or kept as the watchdog
// rules say; that the next ordinary call to the same plugin works, on fresh
// globals where the runtime was recreated; that a second, well-behaved
// plugin's calls complete while the hostile one runs; and that workers,
// abandoned-worker counts and loaded runtimes do not accumulate over
// repetitions.
//
// Determinism: limits are tiny so real CPU spinning lasts milliseconds
// (thread CPU time, so a busy machine only makes it slower, not different);
// deadlines run on a fake clock; waits are on events (observer events, stall
// signals, host requests, futures, isolate exits), never on fixed delays.
// Run this file's tests alone, never two `dart test` processes in this
// package at once.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/plugin_runtime.dart'
    show PluginRuntimeTesting;
import 'package:golpo_plugin_host/src/runtime/plugin_worker.dart'
    show WorkerStall;
import 'package:test/test.dart';

import '../support/shim.dart' show hostileFixture;

/// Small and fast: a runaway call hits its CPU budget in milliseconds, and
/// a 256 KB stack overflows quickly.
const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 200),
);

/// A tiny heap and a generous budget: an allocation bomb must trip the heap
/// limit, never the CPU budget, however slow the machine is.
const _tinyHeap = SandboxLimits(
  memoryBytes: 8 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 60),
);

/// A CPU budget no test reaches: only the deadline or a cancel stops a loop.
const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

const _search = {PluginCapability.search};
const _searchAndSource = {PluginCapability.search, PluginCapability.source};

/// The well-behaved neighbour: answers at once, keeps no state.
const _neighbourSource = '''
function search(q) { return { echo: q, items: [1, 2, 3] }; }
function getDetails(id) { return { id: id }; }
''';

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

// ---------------------------------------------------------------------------
// Fakes.

/// A clock whose time moves only when the test advances it.
final class FakeClock implements WatchdogClock {
  Duration _now = Duration.zero;
  final _timers = <_FakeTimer>[];

  @override
  Duration get now => _now;

  @override
  Timer timer(Duration duration, void Function() callback) {
    final t = _FakeTimer(_now + duration, callback);
    _timers.add(t);
    return t;
  }

  /// Moves time forward by [by], firing due timers in order.
  void advance(Duration by) {
    final until = _now + by;
    while (true) {
      final due = _timers.where((t) => t.isActive && t.due <= until).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      t._fire();
    }
    _now = until;
    _timers.removeWhere((t) => !t.isActive);
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._callback);

  final Duration due;
  final void Function() _callback;
  bool _active = true;

  void _fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() => _active = false;
}

/// Answers host requests only when the test says so (never, by default).
final class HeldDispatcher implements HostDispatcher {
  final requests = <HostRequest>[];
  final _held = <HostRequest, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final c = Completer<Object?>();
    _held[request] = c;
    _arrived.add(request);
    return c.future;
  }

  List<HostRequest> of(String pluginId) => [
    for (final r in requests)
      if (r.pluginId == pluginId) r,
  ];

  void answer(HostRequest r, Object? value) => _held[r]!.complete(value);

  /// Completes when [pluginId] has made [count] requests in all.
  Future<void> waitFor(String pluginId, [int count = 1]) async {
    if (of(pluginId).length < count) {
      await _arrived.stream.firstWhere((_) => of(pluginId).length >= count);
    }
  }
}

final class RecordingObserver extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];
  var started = 0;

  @override
  void callStarted(int callId, String entryPoint) => started++;

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

final class RecordingSink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

/// Signals from a stalling worker (`'load'` / `'call'`).
final class StallSignals {
  StallSignals() {
    _port.listen((m) {
      seen.add(m as String);
      _arrived.add(m);
    });
  }

  final _port = ReceivePort('stall signals');
  final _arrived = StreamController<String>.broadcast();
  final seen = <String>[];

  SendPort get port => _port.sendPort;

  Future<void> waitFor(String stage, [int count = 1]) async {
    bool done() => seen.where((s) => s == stage).length >= count;
    if (done()) return;
    await _arrived.stream.firstWhere((_) => done());
  }

  void close() {
    _port.close();
    unawaited(_arrived.close());
  }
}

// ---------------------------------------------------------------------------
// Harness.

final class _Lab {
  _Lab() {
    scheduler = PluginScheduler(
      clock: clock,
      wallClock: () => DateTime.utc(2026, 12, 10),
      observerFor: (id) => observers.putIfAbsent(id, RecordingObserver.new),
      runtimeFactory: (bundle, observer) {
        final rt = PluginRuntime(
          bundle,
          limits: limits[bundle.pluginId] ?? _fast,
          hostDispatcher: dispatcher,
          logSink: sink,
          observer: observer,
          clock: clock,
          signInFlavour: SignInFlavour.open,
        );
        runtimes[bundle.pluginId] = rt;
        return rt;
      },
      signInFlavour: SignInFlavour.open,
    );
    addTearDown(scheduler.dispose);
  }

  final clock = FakeClock();
  final dispatcher = HeldDispatcher();
  final sink = RecordingSink();
  final observers = <String, RecordingObserver>{};
  final runtimes = <String, PluginRuntime>{};
  final limits = <String, SandboxLimits>{};
  late final PluginScheduler scheduler;
  String? _neighbour;

  PluginRuntime rt(String id) => runtimes[id]!;
  RecordingObserver obs(String id) => observers[id]!;

  /// Installs the hostile fixture [file] as a plugin; returns its id.
  Future<String> install(
    String file, {
    Set<PluginCapability> capabilities = _search,
    SandboxLimits? sandbox,
  }) => _install(
    hostileFixture(file),
    capabilities: capabilities,
    sandbox: sandbox,
  );

  /// Installs [source] as a plugin.
  Future<String> installSource(
    String source, {
    Set<PluginCapability> capabilities = _search,
    SandboxLimits? sandbox,
  }) => _install(source, capabilities: capabilities, sandbox: sandbox);

  Future<String> _install(
    String source, {
    required Set<PluginCapability> capabilities,
    SandboxLimits? sandbox,
  }) async {
    final file = File('${_dir.path}/bundle-${_n++}.js')
      ..writeAsStringSync(source);
    final id = 'test.abuse.p$_n';
    if (sandbox != null) limits[id] = sandbox;
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: capabilities,
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
      ),
    );
    return id;
  }

  /// The id of the well-behaved neighbour plugin (installed on first use).
  Future<String> neighbour() async =>
      _neighbour ??= await installSource(_neighbourSource);

  /// A call, as the future of its value or its error.
  Future<Object?> call(
    String id,
    String entry, [
    List<Object?> args = const [],
    CallCancellation? cancellation,
  ]) => scheduler
      .call(id, entry, args: args, cancellation: cancellation)
      .then<Object?>((v) => v, onError: (Object e) => e);

  /// Calls the neighbour [times] times and checks every answer.
  Future<void> neighbourWorks([int times = 3]) async {
    final id = await neighbour();
    final answers = await Future.wait([
      for (var i = 0; i < times; i++) call(id, 'search', ['q$i']),
    ]);
    for (var i = 0; i < times; i++) {
      expect(answers[i], {
        'echo': 'q$i',
        'items': [1, 2, 3],
      }, reason: 'neighbour call $i');
    }
  }

  /// Workers whose exit we still wait for.
  final exits = <Future<void>>[];

  /// Registers the current worker of [id] for the exit check.
  void watchWorker(String id) {
    final isolate = rt(id).workerIsolate;
    if (isolate != null) exits.add(_exitOf(isolate));
  }
}

Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

TypeMatcher<PluginFault> _fault(PluginFaultReason reason) =>
    isA<PluginFault>().having((f) => f.reason, 'reason', reason);

Map<String, Object?> _asMap(Object? v) => (v! as Map).cast<String, Object?>();

const _thirty = Duration(seconds: 30);

/// Runs `search(shape, ...args)` of [id] (a fixture whose `getDetails`
/// returns `{ok, calls}`) and checks everything the spec and the watchdog
/// rules require of an abuse that ends in [reason]:
///
/// - the call fails with exactly that fault, naming the entry point;
/// - without the injected clock moving (no deadline was needed);
/// - exactly one fault event, with the runtime [discarded] or kept, and the
///   worker not abandoned;
/// - a discarded runtime is unloaded and its worker isolate exits; a kept
///   one stays ready;
/// - the next ordinary call works: on fresh globals (`calls` is 1 again and
///   the load count went up) after a discard, on the same ones otherwise;
/// - a well-behaved neighbour plugin answers while the hostile call runs.
Future<PluginFault> _abuse(
  _Lab lab,
  String id,
  String shape,
  PluginFaultReason reason, {
  required bool discarded,
  List<Object?> extra = const [],
}) async {
  final before = _asMap(await lab.call(id, 'getDetails'));
  expect(before['ok'], isTrue, reason: 'the plugin works before the abuse');
  final calls = before['calls']! as int;
  final loads = lab.rt(id).loadCount;
  final faultsBefore = lab.obs(id).faults.length;
  final clockBefore = lab.clock.now;
  lab.watchWorker(id);
  final exited = lab.exits.last;

  final hostile = lab.call(id, 'search', [shape, ...extra]);
  await lab.neighbourWorks();
  final error = await hostile;

  expect(error, _fault(reason), reason: '$shape: $error');
  final fault = error! as PluginFault;
  expect(fault.entryPoint, 'search');
  expect(lab.clock.now, clockBefore, reason: 'ended without any deadline');
  final events = lab.obs(id).faults.sublist(faultsBefore);
  expect(events, hasLength(1), reason: '$shape: one fault event');
  expect(events.single.reason, reason);
  expect(events.single.runtimeDiscarded, discarded, reason: shape);
  expect(events.single.workerAbandoned, isFalse, reason: shape);
  if (discarded) {
    expect(lab.rt(id).state, PluginRuntimeState.unloaded, reason: shape);
    await exited.timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail('$shape: the worker isolate did not exit'),
    );
  } else {
    expect(lab.rt(id).state, PluginRuntimeState.ready, reason: shape);
  }

  final after = _asMap(await lab.call(id, 'getDetails'));
  expect(after['ok'], isTrue, reason: '$shape: the plugin still works');
  if (discarded) {
    expect(after['calls'], 1, reason: '$shape: fresh globals');
    expect(lab.rt(id).loadCount, loads + 1, reason: '$shape: recreated');
  } else {
    expect(after['calls'], calls + 1, reason: '$shape: same runtime');
    expect(lab.rt(id).loadCount, loads, reason: '$shape: not recreated');
  }
  expect(lab.scheduler.suspensionOf(id), isNull);
  return fault;
}

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-abuse-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('infinite loop inside a call (cpu-limit) (T5)', () {
    for (final shape in [
      'for',
      'while',
      'async',
      'microtasks',
      'promise-chain',
      'catch',
      'finally',
      'regex',
      'async-generator',
    ]) {
      test('$shape: cpu-limit, runtime discarded, next call on fresh '
          'globals', () async {
        final lab = _Lab();
        final id = await lab.install('abuse-infinite-loop.js');
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.cpuLimit,
          discarded: true,
        );
      });
    }

    test(
      'an endless chain of adopted promises grows the heap: memory-limit',
      () async {
        final lab = _Lab();
        final id = await lab.install(
          'abuse-infinite-loop.js',
          sandbox: _tinyHeap,
        );
        await _abuse(
          lab,
          id,
          'promise-adopt',
          PluginFaultReason.memoryLimit,
          discarded: true,
        );
      },
    );

    test('a thenable result is data, not a promise: invalid-output, its then '
        'never runs', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js');
      await _abuse(
        lab,
        id,
        'thenable',
        PluginFaultReason.invalidOutput,
        discarded: false,
      );
    });

    test('the interrupt cannot be caught or finalised away', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js');
      for (final shape in ['catch', 'finally']) {
        final fault = await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.cpuLimit,
          discarded: true,
        );
        expect(fault.thrown, isNull, reason: 'not a plugin exception');
      }
    });

    test('with the default budget the call ends within the spec bound of 3 s '
        'of CPU (budget 2 s)', () {
      expect(pluginCpuBudget, const Duration(seconds: 2));
      expect(pluginCpuBudget, lessThan(const Duration(seconds: 3)));
    });
  });

  group('infinite loop at top level (load)', () {
    test('every call fails with cpu-limit during the load; nothing is kept; '
        'five faults suspend the plugin', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-top-level-loop.js');
      for (var i = 1; i <= pluginFaultSuspendThreshold; i++) {
        lab.watchWorker(id);
        final result = await lab.call(id, 'search');
        expect(result, _fault(PluginFaultReason.cpuLimit));
        expect(
          lab.rt(id).state,
          i < pluginFaultSuspendThreshold
              ? PluginRuntimeState.unloaded
              : PluginRuntimeState.suspended,
        );
        expect(lab.rt(id).loadCount, 0, reason: 'the load never succeeded');
        final event = lab.obs(id).faults.last;
        expect(event.duringLoad, isTrue);
        expect(event.runtimeDiscarded, isTrue);
        expect(event.workerAbandoned, isFalse);
        expect(lab.obs(id).faults, hasLength(i));
      }
      expect(lab.clock.now, Duration.zero, reason: 'no deadline was needed');
      expect(
        lab.scheduler.suspensionOf(id)?.reason,
        SuspensionReason.repeatedFaults,
      );
      expect(await lab.call(id, 'search'), isA<PluginSuspended>());
      await Future.wait(lab.exits);
      await lab.neighbourWorks();
    });

    test('under a large CPU budget the load deadline (10 s) stops it; the '
        'neighbour answers meanwhile', () async {
      final lab = _Lab();
      final id = await lab.install(
        'abuse-top-level-loop.js',
        sandbox: _endless,
      );
      final signals = StallSignals();
      addTearDown(signals.close);
      lab.rt(id).stallNextWorkerForTesting(WorkerStall(reached: signals.port));
      final pending = lab.call(id, 'search');
      await signals.waitFor('load');
      await lab.neighbourWorks();
      lab.clock.advance(pluginLoadDeadline - const Duration(seconds: 1));
      expect(lab.rt(id).state, PluginRuntimeState.loading);
      lab.clock.advance(const Duration(seconds: 1));
      expect(await pending, _fault(PluginFaultReason.timeout));
      expect(lab.rt(id).state, PluginRuntimeState.unloaded);
      final event = lab.obs(id).faults.single;
      expect(event.duringLoad, isTrue);
      expect(event.runtimeDiscarded, isTrue);
    });
  });

  group('allocation bombs (memory-limit)', () {
    const shapes = ['array', 'string', 'typed', 'objects', 'closures', 'map'];
    for (final shape in shapes) {
      for (final guarded in [false, true]) {
        test('$shape${guarded ? ' inside try/catch' : ''}: memory-limit, '
            'runtime discarded, next call on fresh globals', () async {
          final lab = _Lab();
          final id = await lab.install(
            'abuse-allocation-bomb.js',
            sandbox: _tinyHeap,
          );
          await _abuse(
            lab,
            id,
            shape,
            PluginFaultReason.memoryLimit,
            discarded: true,
            extra: [guarded],
          );
        });
      }
    }
  });

  group('allocations the engine refuses outright (exception)', () {
    for (final shape in ['string-doubling', 'huge-buffer']) {
      test('$shape: a plugin exception, runtime kept; a plugin that catches '
          'it carries on', () async {
        final lab = _Lab();
        final id = await lab.install(
          'abuse-allocation-bomb.js',
          sandbox: _tinyHeap,
        );
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.exception,
          discarded: false,
        );
        if (shape == 'huge-buffer') {
          expect(
            await lab.call(id, 'search', [shape, true]),
            startsWith('survived: '),
          );
          expect(lab.obs(id).faults, hasLength(1));
        }
      });
    }
  });

  group('deep recursion (memory-limit, stack)', () {
    const shapes = [
      'plain',
      'mutual',
      'async',
      'to-string',
      'getter',
      'json',
      'constructor',
      'proxy',
    ];
    for (final shape in shapes) {
      for (final guarded in [false, true]) {
        test('$shape${guarded ? ' inside try/catch' : ''}: memory-limit, '
            'runtime discarded, next call on fresh globals', () async {
          final lab = _Lab();
          final id = await lab.install('abuse-deep-recursion.js');
          await _abuse(
            lab,
            id,
            shape,
            PluginFaultReason.memoryLimit,
            discarded: true,
            extra: [guarded],
          );
        });
      }
    }

    // Found by PLG-213: an overflowed stack used to surface as a catchable
    // RangeError. It is now uncatchable like the heap limit (patched engine,
    // see test/native/stack_overflow_test.dart), so wrapping the recursion
    // in try/catch changes nothing: the call fails with memory-limit and
    // the runtime is discarded.
    test('a plugin cannot swallow a stack overflow by catching it', () async {
      for (final shape in ['plain', 'mutual', 'to-string', 'getter']) {
        final lab = _Lab();
        final id = await lab.install('abuse-deep-recursion.js');
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.memoryLimit,
          discarded: true,
          extra: [true],
        );
      }
    });
  });

  group('oversized results (output-limit)', () {
    for (final shape in [
      'string',
      'strings',
      'keys',
      'items-5001',
      'items-split',
    ]) {
      test('$shape: output-limit, nothing consumed, runtime kept', () async {
        final lab = _Lab();
        final id = await lab.install('abuse-oversized-output.js');
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.outputLimit,
          discarded: false,
        );
      });
    }

    test('a 3 MB value passed to a host service is refused, not '
        'dispatched', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-oversized-output.js');
      final result = await lab.call(id, 'search', ['host-arg']);
      expect(result, isA<PluginFault>());
      expect(
        lab.dispatcher.of(id),
        isEmpty,
        reason: 'nothing reached the host',
      );
      expect(lab.rt(id).state, PluginRuntimeState.ready);
    });

    test(
      'the limits are exact: 5,000 elements and a 1 MB string pass',
      () async {
        final lab = _Lab();
        final id = await lab.install('abuse-oversized-output.js');
        expect(
          await lab.call(id, 'search', ['items-5000']),
          hasLength(maxPluginValueItems),
        );
        expect(await lab.call(id, 'search', ['ok-big-string']), 1024 * 1024);
        expect(lab.obs(id).faults, isEmpty);
      },
    );
  });

  group('deep nesting (output-limit)', () {
    for (final shape in [
      'objects-33',
      'objects-1000',
      'arrays-1000',
      'objects-100000',
      'arrays-100000',
    ]) {
      test('$shape: output-limit, runtime kept', () async {
        final lab = _Lab();
        final id = await lab.install('abuse-deep-nesting.js');
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.outputLimit,
          discarded: false,
        );
      });
    }

    test('nesting of exactly $maxPluginValueDepth passes', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-deep-nesting.js');
      for (final shape in ['objects-32', 'arrays-32']) {
        expect(await lab.call(id, 'search', [shape]), isNotNull, reason: shape);
      }
      expect(lab.obs(id).faults, isEmpty);
    });
  });

  group('results the host must not execute', () {
    test('a looping getter is never run: invalid-output, getter body '
        'untouched', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-getter-result.js');
      for (final shape in ['getter', 'nested', 'array-index', 'defined']) {
        final result = await lab.call(id, 'search', [shape]);
        expect(result, _fault(PluginFaultReason.invalidOutput), reason: shape);
        expect(lab.obs(id).faults.last.runtimeDiscarded, isFalse);
        expect(lab.rt(id).state, PluginRuntimeState.ready);
        expect(
          _asMap(await lab.call(id, 'getDetails'))['trapRuns'],
          0,
          reason: '$shape: the getter body never executed',
        );
      }
      expect(lab.clock.now, Duration.zero);
      await lab.neighbourWorks();
    });

    for (final shape in [
      'setter',
      'to-json',
      'value-of',
      'symbol',
      'function',
    ]) {
      test(
        '$shape: no plugin code runs while the result is converted',
        () async {
          final lab = _Lab();
          final id = await lab.install('abuse-getter-result.js');
          final result = await lab.call(id, 'search', [shape]);
          // Whether such a member is refused or stripped, it never runs.
          expect(
            result,
            anyOf(
              _fault(PluginFaultReason.invalidOutput),
              isA<Map<Object?, Object?>>(),
            ),
            reason: '$shape: $result',
          );
          expect(_asMap(await lab.call(id, 'getDetails'))['trapRuns'], 0);
          expect(lab.rt(id).state, PluginRuntimeState.ready);
        },
      );
    }

    for (final shape in ['object', 'array', 'nested', 'function', 'revoked']) {
      test('a Proxy result ($shape): invalid-output, no trap runs', () async {
        final lab = _Lab();
        final id = await lab.install('abuse-proxy-result.js');
        final result = await lab.call(id, 'search', [shape]);
        expect(result, _fault(PluginFaultReason.invalidOutput), reason: shape);
        expect(lab.obs(id).faults.single.runtimeDiscarded, isFalse);
        expect(_asMap(await lab.call(id, 'getDetails'))['trapRuns'], 0);
        expect(lab.clock.now, Duration.zero);
      });
    }

    for (final shape in ['self', 'mutual', 'array', 'deep']) {
      test('cyclic result ($shape): invalid-output, runtime kept', () async {
        final lab = _Lab();
        final id = await lab.install('abuse-cyclic-result.js');
        await _abuse(
          lab,
          id,
          shape,
          PluginFaultReason.invalidOutput,
          discarded: false,
        );
      });
    }

    test('a shared reference that is not a cycle is accepted', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-cyclic-result.js');
      expect(await lab.call(id, 'search', ['diamond']), {
        'a': {'n': 1},
        'b': {'n': 1},
        'c': [
          {'n': 1},
          {'n': 1},
        ],
      });
    });
  });

  group('never-resolving promises (timeout)', () {
    test('nothing pending: the call can never settle and times out at '
        'once, runtime kept', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-never-resolving.js');
      await _abuse(
        lab,
        id,
        'bare',
        PluginFaultReason.timeout,
        discarded: false,
      );
    });

    test(
      'a promise combined with a pending host call waits for the '
      'deadline, which aborts the call; the neighbour answers meanwhile',
      () async {
        for (final shape in ['fetch', 'fetch-loop', 'all', 'unawaited']) {
          final lab = _Lab();
          final id = await lab.install('abuse-never-resolving.js');
          final pending = lab.call(id, 'search', [shape]);
          await lab.dispatcher.waitFor(id);
          await lab.neighbourWorks();
          final request = lab.dispatcher.of(id).first;
          lab.clock.advance(_thirty - const Duration(milliseconds: 1));
          expect(request.cancellation.isCancelled, isFalse, reason: shape);
          lab.clock.advance(const Duration(milliseconds: 1));
          expect(
            await pending,
            _fault(PluginFaultReason.timeout),
            reason: shape,
          );
          expect(request.cancellation.isCancelled, isTrue, reason: shape);
          expect(lab.rt(id).pendingHostRequests, 0);
          // A wait for the host is not running code: the runtime stays.
          expect(lab.rt(id).state, PluginRuntimeState.ready);
          expect(lab.obs(id).faults.single.runtimeDiscarded, isFalse);
          expect(_asMap(await lab.call(id, 'getDetails'))['calls'], 1);
        }
      },
    );

    test('getDownload has 120 s, not 30 s', () async {
      final lab = _Lab();
      final id = await lab.install(
        'abuse-never-resolving.js',
        capabilities: _searchAndSource,
      );
      final pending = lab.call(id, 'getDownload', ['b']);
      await lab.dispatcher.waitFor(id);
      lab.clock.advance(const Duration(seconds: 119));
      await lab.neighbourWorks(1);
      expect(lab.rt(id).state, PluginRuntimeState.busy);
      lab.clock.advance(const Duration(seconds: 1));
      expect(await pending, _fault(PluginFaultReason.timeout));
    });

    test('endless microtasks are CPU, not a wait: cpu-limit', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js');
      final result = await lab.call(id, 'search', ['microtasks']);
      expect(result, _fault(PluginFaultReason.cpuLimit));
      expect(lab.clock.now, Duration.zero);
    });
  });

  group('floods', () {
    test('5,000 unhandled rejections do not stall the host', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-rejection-flood.js');
      expect(await lab.call(id, 'search', ['unhandled']), 'done');
      expect(await lab.call(id, 'search', ['awaited']), 2000);
      expect(lab.obs(id).faults, isEmpty);
      await _abuse(
        lab,
        id,
        'forever',
        PluginFaultReason.cpuLimit,
        discarded: true,
      );
    });

    test(
      'a log flood is bounded per call and the call still succeeds',
      () async {
        final lab = _Lab();
        final id = await lab.install('abuse-log-flood.js');
        for (var round = 0; round < 3; round++) {
          final before = lab.sink.entries.length;
          expect(await lab.call(id, 'search', [50000]), 'logged');
          final added = lab.sink.entries.length - before;
          expect(
            added,
            lessThanOrEqualTo(maxLogEntriesPerCall + 1),
            reason: 'round $round: entries plus one notice',
          );
          expect(added, greaterThan(0));
        }
        expect(lab.sink.entries.where((e) => e.fromHost), hasLength(3));
        expect(lab.obs(id).faults, isEmpty);
      },
    );

    test('a host-call flood past $maxHostCallsInFlight is refused inside the '
        'sandbox', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-host-flood.js');
      final pending = lab.call(id, 'search', ['await']);
      await lab.dispatcher.waitFor(id, maxHostCallsInFlight);
      expect(lab.rt(id).pendingHostRequests, maxHostCallsInFlight);
      for (final r in lab.dispatcher.of(id)) {
        lab.dispatcher.answer(r, null);
      }
      expect(await pending, {'ok': 64, 'host-call-limit': 136});
      expect(lab.dispatcher.of(id), hasLength(maxHostCallsInFlight));
      expect(lab.obs(id).faults, isEmpty);
    });

    test('unanswered host calls left pending are aborted when the call '
        'ends', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-host-flood.js');
      expect(await lab.call(id, 'search', ['unawaited']), 'left them pending');
      // The host starts a plugin's requests in turns (UiShare), so on a busy
      // machine the call can end before all of them were started. Those are
      // dropped, never started; every started one is cancelled.
      expect(
        lab.dispatcher.of(id).length,
        inInclusiveRange(1, maxHostCallsInFlight),
      );
      expect(
        lab.dispatcher.of(id).every((r) => r.cancellation.isCancelled),
        isTrue,
      );
      expect(lab.rt(id).pendingHostRequests, 0);
      // The next call has the whole allowance and starts nothing left over.
      final started = lab.dispatcher.of(id).length;
      expect(await lab.call(id, 'search', ['unawaited']), 'left them pending');
      expect(
        lab.dispatcher.of(id).length - started,
        inInclusiveRange(1, maxHostCallsInFlight),
      );
      expect(lab.obs(id).faults, isEmpty);
    });
  });

  group('the rest of the app keeps working while a plugin spins (T5)', () {
    test('a runaway call and a deadline-bound one never delay a neighbour '
        '(event-based)', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js', sandbox: _endless);
      final signals = StallSignals();
      addTearDown(signals.close);
      lab.rt(id).stallNextWorkerForTesting(WorkerStall(reached: signals.port));
      final spinning = lab.call(id, 'search', ['while']);
      await signals.waitFor('call');
      // Mid-call, with a 120 s CPU budget: only the deadline can stop it.
      for (var i = 0; i < 5; i++) {
        await lab.neighbourWorks(2);
      }
      expect(lab.scheduler.stateOf(id), PluginRuntimeState.busy);
      lab.clock.advance(_thirty - const Duration(milliseconds: 1));
      expect(lab.scheduler.stateOf(id), PluginRuntimeState.busy);
      await lab.neighbourWorks(1);
      lab.clock.advance(const Duration(milliseconds: 1));
      final error = await spinning;
      expect(error, _fault(PluginFaultReason.timeout));
      expect(lab.scheduler.stateOf(id), PluginRuntimeState.unloaded);
      final event = lab.obs(id).faults.single;
      expect(event.runtimeDiscarded, isTrue);
      expect(event.workerAbandoned, isFalse, reason: 'the interrupt landed');
      expect(AbandonedWorkers.running, 0);
      await lab.neighbourWorks();
    });

    test('calls queued behind a runaway call keep their place and run on a '
        'fresh runtime afterwards', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js');
      final first = lab.call(id, 'search', ['while']);
      final queued = [for (var i = 0; i < 2; i++) lab.call(id, 'getDetails')];
      expect(lab.scheduler.queuedCalls(id), greaterThan(0));
      expect(await first, _fault(PluginFaultReason.cpuLimit));
      final results = await Future.wait(queued);
      expect(_asMap(results[0])['calls'], 1);
      expect(_asMap(results[1])['calls'], 2);
    });
  });

  group('repeated abuse does not accumulate', () {
    test('allocation bombs, recursion and loops: every worker exits, no '
        'worker is abandoned, runtimes are recreated one at a time', () async {
      final abandonedBefore = AbandonedWorkers.total;
      final runningBefore = AbandonedWorkers.running;
      final unconfirmedBefore = AbandonedWorkers.unconfirmed;
      final lab = _Lab();
      final bomb = await lab.install(
        'abuse-allocation-bomb.js',
        sandbox: _tinyHeap,
      );
      final recursion = await lab.install('abuse-deep-recursion.js');
      final spin = await lab.install('abuse-infinite-loop.js');
      final cases = [
        (bomb, 'array', PluginFaultReason.memoryLimit),
        (bomb, 'objects', PluginFaultReason.memoryLimit),
        (bomb, 'typed', PluginFaultReason.memoryLimit),
        (recursion, 'plain', PluginFaultReason.memoryLimit),
        (spin, 'while', PluginFaultReason.cpuLimit),
      ];
      const repeats = 5;
      for (var i = 0; i < repeats; i++) {
        for (final (id, shape, reason) in cases) {
          // Load a runtime first so its worker is known, then abuse it.
          await lab.call(id, 'getDetails');
          lab.watchWorker(id);
          expect(
            await lab.call(id, 'search', [shape]),
            _fault(reason),
            reason: '$shape #$i',
          );
          expect(lab.scheduler.stateOf(id), PluginRuntimeState.unloaded);
          // Keep the faults out of one window: this is about leaks, the
          // suspension rule has its own tests.
          lab.clock.advance(pluginFaultWindow);
        }
      }
      // A good call after each plugin's repeated abuse starts a runtime.
      for (final id in {bomb, recursion, spin}) {
        expect(_asMap(await lab.call(id, 'getDetails'))['calls'], 1);
      }
      expect(lab.exits, hasLength(repeats * cases.length));
      // Every worker that ever ran exits once its runtime was freed.
      await Future.wait(lab.exits).timeout(
        const Duration(seconds: 30),
        onTimeout: () => fail('a worker isolate did not exit'),
      );
      expect(AbandonedWorkers.total, abandonedBefore);
      expect(AbandonedWorkers.running, runningBefore);
      expect(AbandonedWorkers.unconfirmed, unconfirmedBefore);
      // Only the three plugins' current runtimes are loaded.
      var loaded = 0;
      for (final id in lab.scheduler.pluginIds) {
        final state = lab.scheduler.stateOf(id);
        if (state == PluginRuntimeState.ready) loaded++;
      }
      expect(loaded, 3);
      expect(lab.dispatcher.requests, isEmpty);
    });
  });

  group('repeated faults suspend the plugin (T5)', () {
    for (final (fixture, shape, reason, sandbox) in [
      ('abuse-infinite-loop.js', 'while', PluginFaultReason.cpuLimit, _fast),
      (
        'abuse-allocation-bomb.js',
        'array',
        PluginFaultReason.memoryLimit,
        _tinyHeap,
      ),
      (
        'abuse-deep-recursion.js',
        'plain',
        PluginFaultReason.memoryLimit,
        _fast,
      ),
      (
        'abuse-oversized-output.js',
        'string',
        PluginFaultReason.outputLimit,
        _fast,
      ),
      (
        'abuse-cyclic-result.js',
        'self',
        PluginFaultReason.invalidOutput,
        _fast,
      ),
    ]) {
      test('$fixture/$shape: five ${reason.wireName} faults in 10 minutes '
          'suspend it; others are unaffected', () async {
        final lab = _Lab();
        final id = await lab.install(fixture, sandbox: sandbox);
        for (var i = 1; i <= pluginFaultSuspendThreshold; i++) {
          expect(await lab.call(id, 'search', [shape]), _fault(reason));
          expect(
            lab.scheduler.suspensionOf(id) == null,
            i < pluginFaultSuspendThreshold,
            reason: 'suspended exactly at the fifth fault (fault $i)',
          );
          lab.clock.advance(const Duration(seconds: 30));
        }
        final suspension = lab.scheduler.suspensionOf(id)!;
        expect(suspension.reason, SuspensionReason.repeatedFaults);
        expect(suspension.faults, hasLength(pluginFaultSuspendThreshold));
        final loads = lab.rt(id).loadCount;
        expect(await lab.call(id, 'getDetails'), isA<PluginSuspended>());
        expect(await lab.call(id, 'search', [shape]), isA<PluginSuspended>());
        expect(lab.rt(id).loadCount, loads, reason: 'no runtime was started');
        expect(lab.obs(id).faults, hasLength(pluginFaultSuspendThreshold));
        await lab.neighbourWorks();
      });
    }

    test('faults further apart than 10 minutes do not add up', () async {
      final lab = _Lab();
      final id = await lab.install('abuse-infinite-loop.js');
      for (var i = 0; i < 2 * pluginFaultSuspendThreshold; i++) {
        expect(
          await lab.call(id, 'search', ['while']),
          _fault(PluginFaultReason.cpuLimit),
        );
        lab.clock.advance(pluginFaultWindow);
      }
      expect(lab.scheduler.suspensionOf(id), isNull);
    });

    // Records the scheduler's current rule (PLG-302 may change it): a plugin
    // that only ever throws deliberate `host.PluginError`s with the
    // non-fault codes of the taxonomy is never suspended, however often.
    test(
      'a plugin that only throws host.PluginError taxonomy codes is not '
      'suspended, and a look-alike Error with a code counts as a fault',
      () async {
        final lab = _Lab();
        final id = await lab.installSource('''
        function search(code) { throw new host.PluginError(code, 'hostile ' + code); }
        async function getDetails(code) {
          throw new host.PluginError(code, 'hostile ' + code);
        }
      ''');
        const codes = [
          'auth-required',
          'not-entitled',
          'rate-limited',
          'network',
        ];
        for (var i = 0; i < 3 * pluginFaultSuspendThreshold; i++) {
          final code = codes[i % 4];
          for (final entry in ['search', 'getDetails']) {
            final result = await lab.call(id, entry, [code]);
            expect(
              result,
              isA<PluginReportedError>(),
              reason: '$entry throws $code and the host reports it as such',
            );
          }
        }
        expect(lab.scheduler.suspensionOf(id), isNull);
        expect(
          lab.obs(id).faults,
          isEmpty,
          reason: 'taxonomy errors are not reported as faults',
        );
        // Any other code does count.
        for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
          await lab.call(id, 'search', ['made-up']);
        }
        expect(lab.scheduler.suspensionOf(id), isNotNull);

        // An ordinary Error that merely carries a taxonomy code is not a
        // PluginError: it is a fault and counts toward suspension.
        final fake = await lab.installSource('''
        function search(code) {
          const e = new Error('look-alike ' + code);
          e.code = code;
          throw e;
        }
        function getDetails() { return 1; }
      ''');
        for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
          final result = await lab.call(fake, 'search', [codes[i % 4]]);
          expect(result, _fault(PluginFaultReason.exception));
        }
        expect(lab.scheduler.suspensionOf(fake), isNotNull);
      },
    );
  });

  test('the fixtures are valid: the unknown shape of every fixture is '
      'reported, not faulted', () async {
    final lab = _Lab();
    for (final file in [
      'abuse-infinite-loop.js',
      'abuse-allocation-bomb.js',
      'abuse-deep-recursion.js',
      'abuse-oversized-output.js',
      'abuse-deep-nesting.js',
      'abuse-getter-result.js',
      'abuse-cyclic-result.js',
      'abuse-never-resolving.js',
      'abuse-proxy-result.js',
      'abuse-rejection-flood.js',
    ]) {
      final id = await lab.install(file);
      expect(
        await lab.call(id, 'search', ['no-such-shape']),
        'unknown shape no-such-shape',
        reason: file,
      );
    }
    expect(jsonEncode(lab.sink.entries.length), '0');
  });
}
