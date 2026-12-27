// The watchdog (task 2.7 of add-plugin-runtime): per-entry-point wall-clock
// deadlines, the CPU budget excluding host waits, cancellation that aborts
// pending host operations, worker abandonment after the cancel grace, and
// runtime recreation after limit faults, against real QuickJS.
//
// Determinism: deadlines, graces and kill delays run on a fake clock the
// test advances, so no test sleeps through a deadline. A stalling test
// worker (the runtime's hidden test seam) signals when it is about to run
// plugin code, so a cancel provably lands on running code. CPU limits are
// thread CPU time measured by the shim, so a loaded machine only makes them
// slower, not different. Waits are on events (signals, observer events,
// futures, isolate exits); [_eventually] polls counters only after the event
// that changes them has been awaited.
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
import 'package:golpo_plugin_host/src/runtime/plugin_worker.dart'
    show WorkerStall;
import 'package:golpo_plugin_host/src/runtime/quickjs_sandbox.dart';
import 'package:test/test.dart';

/// Small and fast: a runaway call hits its CPU budget quickly.
const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 300),
);

/// A CPU budget no test reaches: only the wall clock can stop a loop.
const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

/// Grants `host.fetch`.
const _domains = ['example.org'];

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

  /// Timers armed and not yet fired or cancelled.
  int get pending => _timers.where((t) => t.isActive).length;

  /// Moves time forward by [by], firing due timers in order (also timers
  /// armed by a callback, when due).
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

/// Answers requests only when the test says so.
final class HeldDispatcher implements HostDispatcher {
  final requests = <HostRequest>[];
  final _held = <int, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final c = Completer<Object?>();
    _held[request.requestId] = c;
    _arrived.add(request);
    return c.future;
  }

  void answer(HostRequest r, Object? value) =>
      _held[r.requestId]!.complete(value);

  Future<void> waitFor(int count) async {
    if (requests.length >= count) return;
    await _arrived.stream.firstWhere((_) => requests.length >= count);
  }
}

/// Answers every request after [delay] of real time.
final class SlowDispatcher implements HostDispatcher {
  SlowDispatcher(this.delay);

  final Duration delay;
  var answered = 0;

  @override
  Future<Object?> dispatch(HostRequest request) =>
      Future<Object?>.delayed(delay, () {
        answered++;
        return 'slow';
      });
}

final class RecordingObserver extends PluginCallObserver {
  final events = <String>[];
  final faults = <PluginFaultEvent>[];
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
      _add('wait $callId $requestId');

  @override
  void hostWaitEnded(int callId, int requestId) =>
      _add('waited $callId $requestId');

  @override
  void callEnded(int callId) => _add('end $callId');

  @override
  void faulted(PluginFaultEvent event) {
    faults.add(event);
    _add('fault ${event.reason.wireName}');
  }

  Future<void> waitFor(bool Function(List<String>) done) async {
    if (done(events)) return;
    await _seen.stream.firstWhere((_) => done(events));
  }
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

  /// Completes when [stage] has been signalled [count] times in all.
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
// Helpers.

PluginRuntime _runtime(
  String source, {
  Set<PluginCapability> capabilities = const {PluginCapability.search},
  HostDispatcher? dispatcher,
  PluginCallObserver? observer,
  SandboxLimits limits = _fast,
  WatchdogClock? clock,
  Duration exitGrace = pluginWorkerExitGrace,
}) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync(source);
  final rt = PluginRuntime(
    PluginBundle(
      pluginId: 'test.watchdog.$_n',
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: _domains,
    ),
    limits: limits,
    hostDispatcher: dispatcher,
    observer: observer,
    clock: clock ?? FakeClock(),
    exitGrace: exitGrace,
    signInFlavour: SignInFlavour.open,
  );
  addTearDown(rt.dispose);
  return rt;
}

/// A bundle whose `search(mode)` runs the branch named [mode]; `count` is a
/// global that survives calls on the same runtime and resets on a fresh
/// one. `getDetails` returns the count.
const _modes = '''
var count = 0;
function spin(n) { var x = 0; for (var i = 0; i < n; i++) { x += i; } return x; }
async function search(mode, arg) {
  count++;
  switch (mode) {
    case 'count': return count;
    case 'loop': while (true) {}
    case 'bomb': { const a = []; while (true) a.push('x'.repeat(65536) + a.length); }
    case 'deep': { const f = (n) => f(n + 1) + 1; return f(0); }
    case 'throw': throw new Error('boom');
    case 'reject': return Promise.reject(new Error('nope'));
    case 'huge': return 'y'.repeat(3 * 1024 * 1024);
    case 'cyclic': { const o = {}; o.self = o; return o; }
    case 'wait': return await host.fetch('a');
    case 'waits': { for (var i = 0; i < arg; i++) await host.fetch('a' + i); return 'waited'; }
    case 'waitThenLoop': { await host.fetch('a'); while (true) {} }
    case 'segments': { for (var i = 0; i < 4; i++) { spin(arg); await host.fetch('s' + i); } return 'done'; }
    case 'segment': { spin(arg); await host.fetch('s'); return 'done'; }
    case 'three': return await Promise.all([host.fetch('a'), host.fetch('b'), host.fetch('c')]);
    case 'serial': { const a = await host.fetch('a'); const b = await host.fetch('b'); return [a, b]; }
    case 'never': return new Promise(() => {});
  }
  return 'unknown ' + mode;
}
async function getDetails(id) { return count; }
''';

Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

/// Polls [condition] across event-loop turns; for counters updated by an
/// event that has already been awaited (a few turns at most).
Future<void> _eventually(bool Function() condition) async {
  for (var i = 0; i < 2000 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue);
}

TypeMatcher<PluginFault> _fault(PluginFaultReason reason) =>
    isA<PluginFault>().having((f) => f.reason, 'reason', reason);

const _thirty = Duration(seconds: 30);
const _grace = Duration(seconds: 2);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-watchdog-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('deadline table (policy.dart)', () {
    test('30 s by default, 120 s for signIn, acquire and getDownload', () {
      expect(pluginCallDeadline, _thirty);
      for (final ep in ['search', 'getDetails', 'getAccount', 'unknownOne']) {
        expect(pluginCallDeadlineFor(ep), _thirty, reason: ep);
      }
      for (final ep in ['signIn', 'acquire', 'getDownload']) {
        expect(pluginCallDeadlineFor(ep), const Duration(seconds: 120));
      }
      expect(pluginLoadDeadline, const Duration(seconds: 10));
      expect(pluginCancelGrace, _grace);
      // Every entry point a capability can require has a deadline.
      final all = requiredEntryPoints(PluginCapability.values);
      expect(all, containsAll(['signIn', 'acquire', 'getDownload']));
      for (final ep in pluginCallDeadlines.keys) {
        expect(all, contains(ep));
      }
    });

    test('each call runs under its entry point\'s deadline', () async {
      final d = HeldDispatcher();
      final rt = _runtime(
        '''
async function getDownload(id) { return await host.fetch('d'); }
''',
        capabilities: const {PluginCapability.source},
        dispatcher: d,
      );
      await rt.load();
      final call = rt.call('getDownload', ['x']);
      final id = rt.activeCallId!;
      expect(rt.deadlineOf(id)!.limit, const Duration(seconds: 120));
      expect(rt.deadlineOf(id + 1), isNull);
      await d.waitFor(1);
      d.answer(d.requests.single, 'ok');
      expect(await call, 'ok');
      expect(rt.deadlineOf(id), isNull);
    });
  });

  group('CallDeadline', () {
    test('expires once, after its limit, not before', () {
      final clock = FakeClock();
      var fired = 0;
      final d = CallDeadline(_thirty, clock, () => fired++);
      clock.advance(const Duration(seconds: 29));
      expect(fired, 0);
      expect(d.remaining, const Duration(seconds: 1));
      clock.advance(const Duration(seconds: 1));
      expect(fired, 1);
      expect(d.hasExpired, isTrue);
      expect(d.remaining, Duration.zero);
      clock.advance(_thirty);
      d
        ..pause()
        ..resume();
      expect(fired, 1);
    });

    test('paused time is not counted (the 2.19 seam)', () {
      final clock = FakeClock();
      var fired = 0;
      final d = CallDeadline(_thirty, clock, () => fired++);
      clock.advance(const Duration(seconds: 10));
      d
        ..pause()
        ..pause();
      expect(d.isPaused, isTrue);
      clock.advance(const Duration(minutes: 5));
      expect(fired, 0);
      expect(d.remaining, const Duration(seconds: 20));
      d
        ..resume()
        ..resume();
      clock.advance(const Duration(seconds: 19));
      expect(fired, 0);
      clock.advance(const Duration(seconds: 1));
      expect(fired, 1);
    });

    test('a stopped deadline never fires and cannot be resumed', () {
      final clock = FakeClock();
      var fired = 0;
      final d = CallDeadline(_thirty, clock, () => fired++)..stop();
      d
        ..pause()
        ..resume();
      clock.advance(const Duration(minutes: 1));
      expect(fired, 0);
      expect(d.isStopped, isTrue);
      expect(clock.pending, 0);
    });
  });

  group('wall-clock deadline', () {
    test('during pure computation: timeout, running code interrupted, '
        'runtime recreated with clean globals', () async {
      final clock = FakeClock();
      final o = RecordingObserver();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, limits: _endless, clock: clock, observer: o)
        ..stallNextWorkerForTesting(WorkerStall(reached: signals.port));
      expect(await rt.run('search', ['count']), 1);
      expect(rt.loadCount, 1);
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      final call = rt.call('search', ['loop']);
      await signals.waitFor('call', 2);
      // The loop is running (or about to) with a 120 s CPU budget: only the
      // deadline can stop it.
      clock.advance(const Duration(seconds: 29));
      expect(rt.state, PluginRuntimeState.busy);
      clock.advance(const Duration(seconds: 1));
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.lastFailure, _fault(PluginFaultReason.timeout));
      await exited;
      final event = o.faults.single;
      expect(event.reason, PluginFaultReason.timeout);
      expect(event.entryPoint, 'search');
      expect(event.pluginId, rt.bundle.pluginId);
      expect(event.runtimeDiscarded, isTrue);
      expect(event.workerAbandoned, isFalse);
      // The next call gets a fresh runtime: the old global count is gone.
      expect(await rt.run('search', ['count']), 1);
      expect(rt.loadCount, 2);
    });

    test('during a host wait: timeout after 30 s, the fetch is aborted, its '
        'late answer discarded, and the runtime kept', () async {
      final clock = FakeClock();
      final d = HeldDispatcher();
      final o = RecordingObserver();
      final rt = _runtime(_modes, clock: clock, dispatcher: d, observer: o);
      expect(await rt.run('search', ['count']), 1);
      final call = rt.call('search', ['wait']);
      await d.waitFor(1);
      final fetch = d.requests.single;
      expect(rt.pendingHostRequests, 1);
      // The request arrives while the worker is still finishing that turn
      // of plugin code. Let it go idle (real time; the deadline runs on the
      // fake clock), or the timeout would interrupt running code and the
      // runtime would rightly be discarded.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      clock.advance(const Duration(seconds: 29, milliseconds: 999));
      expect(fetch.cancellation.isCancelled, isFalse);
      clock.advance(const Duration(milliseconds: 1));
      // Aborted at once, before the worker even confirmed.
      expect(fetch.cancellation.isCancelled, isTrue);
      expect(rt.pendingHostRequests, 0);
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      d.answer(fetch, 'late');
      // Waiting for the host is not running code: the runtime stays.
      expect(rt.state, PluginRuntimeState.ready);
      expect(o.faults.single.runtimeDiscarded, isFalse);
      expect(await rt.call('search', ['count']), 3);
      expect(rt.loadCount, 1);
      expect(d.requests, hasLength(1));
      expect(clock.pending, 0);
    });

    test('a never-settling promise with a pending host request times out '
        'at the deadline', () async {
      final clock = FakeClock();
      final d = HeldDispatcher();
      final rt = _runtime(_modes, clock: clock, dispatcher: d);
      await rt.load();
      final call = rt.call('search', ['wait']);
      await d.waitFor(1);
      clock.advance(_thirty);
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
    });

    test('at load: a top-level loop under a large CPU budget fails the load '
        'with timeout after 10 s', () async {
      final clock = FakeClock();
      final o = RecordingObserver();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(
        'while (true) {}\nfunction search() {}',
        limits: _endless,
        clock: clock,
        observer: o,
      )..stallNextWorkerForTesting(WorkerStall(reached: signals.port));
      final load = rt.load();
      await signals.waitFor('load');
      clock.advance(const Duration(seconds: 9));
      expect(rt.state, PluginRuntimeState.loading);
      clock.advance(const Duration(seconds: 1));
      await expectLater(load, throwsA(_fault(PluginFaultReason.timeout)));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.lastFailure, _fault(PluginFaultReason.timeout));
      expect(rt.loadDeadlineInProgress, isNull);
      final event = o.faults.single;
      expect(event.duringLoad, isTrue);
      expect(event.callId, isNull);
      expect(event.runtimeDiscarded, isTrue);
      expect(event.workerAbandoned, isFalse);
    });

    test('at load: a top-level loop under the default budget is cpu-limit '
        '(spec "Top-level code limited at load")', () async {
      final rt = _runtime('while (true) {}\nfunction search() {}');
      await expectLater(rt.load(), throwsA(_fault(PluginFaultReason.cpuLimit)));
    });

    test('at load: top-level await is a syntax error in a script bundle, not '
        'a wait', () async {
      final rt = _runtime(
        'await new Promise(() => {});\nfunction search() {}',
        clock: FakeClock(),
      );
      await expectLater(
        rt.load(),
        throwsA(_fault(PluginFaultReason.exception)),
      );
    });

    test('a call that finishes in time leaves no timer armed', () async {
      final clock = FakeClock();
      final rt = _runtime(_modes, clock: clock);
      expect(await rt.run('search', ['count']), 1);
      expect(clock.pending, 0);
      clock.advance(const Duration(minutes: 5));
      expect(await rt.call('search', ['count']), 2);
    });
  });

  group('CPU budget (per call, host waits excluded)', () {
    test('a call that waits longer than its budget but computes little '
        'succeeds', () async {
      // 3 waits of 250 ms of real time against a 100 ms budget.
      final rt = _runtime(
        _modes,
        dispatcher: SlowDispatcher(const Duration(milliseconds: 250)),
        limits: const SandboxLimits(
          memoryBytes: 32 << 20,
          stackBytes: 256 << 10,
          cpuBudget: Duration(milliseconds: 100),
        ),
      );
      await rt.load();
      expect(await rt.call('search', ['waits', 3]), 'waited');
    });

    test('computing past the budget is cpu-limit, with or without a host '
        'wait first, and recreates the runtime', () async {
      final o = RecordingObserver();
      final d = HeldDispatcher();
      final rt = _runtime(_modes, dispatcher: d, observer: o);
      expect(await rt.run('search', ['count']), 1);
      await expectLater(
        rt.call('search', ['loop']),
        throwsA(_fault(PluginFaultReason.cpuLimit)),
      );
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(await rt.run('search', ['count']), 1);
      final waited = rt.call('search', ['waitThenLoop']);
      await d.waitFor(1);
      d.answer(d.requests.single, 'go');
      await expectLater(waited, throwsA(_fault(PluginFaultReason.cpuLimit)));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(o.faults.map((f) => f.reason), [
        PluginFaultReason.cpuLimit,
        PluginFaultReason.cpuLimit,
      ]);
      expect(o.faults.every((f) => f.runtimeDiscarded), isTrue);
      expect(await rt.run('search', ['count']), 1);
      expect(rt.loadCount, 3);
    });

    test('the budget is per call: computing segments separated by host '
        'waits add up, and each call starts afresh', () async {
      const budget = Duration(milliseconds: 500);
      // Iterations of spin() costing about 40% of the budget, measured in
      // thread CPU time by the shim itself.
      final n = _calibrate(budget * 0.4);
      final d = HeldDispatcher();
      final rt = _runtime(
        _modes,
        dispatcher: d,
        limits: const SandboxLimits(
          memoryBytes: 32 << 20,
          stackBytes: 256 << 10,
          cpuBudget: budget,
        ),
      );
      await rt.load();
      // One segment (~40%) fits; so does a second call (fresh budget).
      for (var i = 0; i < 2; i++) {
        final one = rt.call('search', ['segment', n]);
        await d.waitFor(i + 1);
        d.answer(d.requests.last, 'x');
        expect(await one, 'done');
      }
      await rt.dispose();
      // Four segments (~160%) in one call do not, although no single run
      // of plugin code comes near the budget.
      final quick = SlowDispatcher(Duration.zero);
      final rt2 = _runtime(
        _modes,
        dispatcher: quick,
        limits: const SandboxLimits(
          memoryBytes: 32 << 20,
          stackBytes: 256 << 10,
          cpuBudget: budget,
        ),
      );
      await rt2.load();
      await expectLater(
        rt2.call('search', ['segments', n]),
        throwsA(_fault(PluginFaultReason.cpuLimit)),
      );
      expect(quick.answered, inInclusiveRange(1, 3), reason: 'mid-call');
    });
  });

  group('limit faults recreate the runtime, other faults do not', () {
    for (final (mode, reason) in [
      ('bomb', PluginFaultReason.memoryLimit),
      ('deep', PluginFaultReason.memoryLimit),
      ('loop', PluginFaultReason.cpuLimit),
    ]) {
      test('$mode: ${reason.wireName}, next call on a fresh runtime with '
          'clean globals', () async {
        final o = RecordingObserver();
        final rt = _runtime(_modes, observer: o);
        expect(await rt.run('search', ['count']), 1);
        expect(await rt.run('search', ['count']), 2);
        final isolate = rt.workerIsolate!;
        final exited = _exitOf(isolate);
        await expectLater(rt.run('search', [mode]), throwsA(_fault(reason)));
        expect(rt.state, PluginRuntimeState.unloaded);
        await exited;
        expect(o.faults.single.runtimeDiscarded, isTrue);
        expect(o.faults.single.entryPoint, 'search');
        // Re-verified and re-evaluated: the global count starts again.
        expect(await rt.run('search', ['count']), 1);
        expect(await rt.run('getDetails', ['x']), 1);
        expect(rt.loadCount, 2);
        expect(rt.workerIsolate, isNot(same(isolate)));
      });
    }

    test('recreation re-verifies the bundle: a bundle changed after the '
        'fault is refused as damaged', () async {
      final rt = _runtime(_modes);
      expect(await rt.run('search', ['count']), 1);
      await expectLater(
        rt.run('search', ['loop']),
        throwsA(_fault(PluginFaultReason.cpuLimit)),
      );
      File(rt.bundle.bundlePath).writeAsStringSync('function search() {}');
      await expectLater(
        rt.run('search', ['count']),
        throwsA(isA<PluginDamaged>()),
      );
    });

    for (final (mode, reason) in [
      ('throw', PluginFaultReason.exception),
      ('reject', PluginFaultReason.exception),
      ('huge', PluginFaultReason.outputLimit),
      ('cyclic', PluginFaultReason.invalidOutput),
      ('never', PluginFaultReason.timeout),
    ]) {
      test(
        '$mode: ${reason.wireName} keeps the runtime and its globals',
        () async {
          final o = RecordingObserver();
          final rt = _runtime(_modes, observer: o);
          expect(await rt.run('search', ['count']), 1);
          await expectLater(rt.run('search', [mode]), throwsA(_fault(reason)));
          expect(rt.state, PluginRuntimeState.ready);
          final event = o.faults.single;
          expect(event.reason, reason);
          expect(event.runtimeDiscarded, isFalse);
          expect(event.workerAbandoned, isFalse);
          expect(await rt.run('search', ['count']), 3);
          expect(rt.loadCount, 1);
        },
      );
    }

    test('a user cancel is not reported as a fault', () async {
      final d = HeldDispatcher();
      final o = RecordingObserver();
      final rt = _runtime(_modes, dispatcher: d, observer: o);
      await rt.load();
      final call = rt.call('search', ['wait']);
      await d.waitFor(1);
      rt.cancel(rt.activeCallId!);
      await expectLater(call, throwsA(isA<PluginCallCancelled>()));
      expect(o.faults, isEmpty);
    });
  });

  group('cancellation aborts pending host operations', () {
    test(
      'every outstanding request\'s cancellation fires exactly once on '
      'timeout; answered ones never fire; late answers are discarded',
      () async {
        final clock = FakeClock();
        final d = HeldDispatcher();
        final o = RecordingObserver();
        final rt = _runtime(_modes, clock: clock, dispatcher: d, observer: o);
        await rt.load();
        final call = rt.call('search', ['three']);
        final callId = rt.activeCallId!;
        await d.waitFor(3);
        final fired = <int, int>{};
        for (final r in d.requests) {
          unawaited(
            r.cancellation.whenCancelled.then(
              (_) => fired[r.requestId] = (fired[r.requestId] ?? 0) + 1,
            ),
          );
        }
        clock.advance(_thirty);
        await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
        // Cancelling again (a user cancel racing the timeout) changes nothing.
        expect(rt.cancel(callId), isFalse);
        for (final r in d.requests) {
          r.cancellation.cancel();
        }
        await Future<void>.delayed(Duration.zero);
        expect(fired, {for (final r in d.requests) r.requestId: 1});
        final waited = o.events.where((e) => e.startsWith('waited')).toList();
        expect(waited, hasLength(3));
        expect(waited.toSet(), hasLength(3));
        for (final r in d.requests) {
          d.answer(r, 'late');
        }
        await Future<void>.delayed(Duration.zero);
        expect(o.events.where((e) => e.startsWith('waited')), hasLength(3));
        // A timeout may leave the runtime ready or free it (when the worker
        // did not confirm the interrupt in time, as on a loaded machine):
        // either way the next call works, reloading if needed.
        expect(await rt.run('getDetails', ['x']), 1);
      },
    );

    test('a request answered before the timeout is not cancelled', () async {
      final clock = FakeClock();
      final d = HeldDispatcher();
      final rt = _runtime(_modes, clock: clock, dispatcher: d);
      await rt.load();
      final call = rt.call('search', ['serial']);
      await d.waitFor(1);
      d.answer(d.requests.first, 'a');
      await d.waitFor(2);
      clock.advance(_thirty);
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      expect(d.requests.first.cancellation.isCancelled, isFalse);
      expect(d.requests.last.cancellation.isCancelled, isTrue);
    });

    test('a user cancel aborts them the same way', () async {
      final d = HeldDispatcher();
      final rt = _runtime(_modes, dispatcher: d);
      await rt.load();
      final call = rt.call('search', ['three']);
      await d.waitFor(3);
      expect(rt.cancel(rt.activeCallId!), isTrue);
      expect(d.requests.every((r) => r.cancellation.isCancelled), isTrue);
      await expectLater(call, throwsA(isA<PluginCallCancelled>()));
    });
  });

  group('abandonment after the cancel grace', () {
    test('a worker stuck in native code: the call fails at the grace, the '
        'worker is killed and frees its own runtime when it returns, and the '
        'next call gets a fresh worker', () async {
      final clock = FakeClock();
      final o = RecordingObserver();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, limits: _endless, clock: clock, observer: o);
      expect(await rt.run('search', ['count']), 1);
      // Reload with a worker that blocks in a native sleep before each call.
      await rt.unload();
      rt.stallNextWorkerForTesting(
        WorkerStall(
          beforeCall: const Duration(milliseconds: 700),
          reached: signals.port,
        ),
      );
      await rt.load();
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      final before = (
        AbandonedWorkers.total,
        AbandonedWorkers.running,
        AbandonedWorkers.unconfirmed,
      );
      final call = rt.call('search', ['loop']);
      await signals.waitFor('call');
      clock.advance(_thirty); // deadline: cancel sent, the worker is asleep
      expect(rt.state, PluginRuntimeState.busy);
      clock.advance(const Duration(milliseconds: 1999));
      expect(rt.state, PluginRuntimeState.busy);
      clock.advance(const Duration(milliseconds: 1));
      // The main isolate stopped waiting: the call has failed already.
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.workerIsolate, isNull);
      expect(rt.abandonedWorkersRunning, 1);
      expect(AbandonedWorkers.total, before.$1 + 1);
      expect(AbandonedWorkers.running, before.$2 + 1);
      final event = o.faults.single;
      expect(event.workerAbandoned, isTrue);
      expect(event.runtimeDiscarded, isTrue);
      // The worker wakes up, is interrupted, frees its runtime and is
      // killed before its next event, long before the kill delay.
      await exited;
      await _eventually(() => rt.abandonedWorkersRunning == 0);
      expect(AbandonedWorkers.running, before.$2);
      expect(AbandonedWorkers.unconfirmed, before.$3);
      expect(clock.pending, 0, reason: 'the escalation timer is cancelled');
      expect(await rt.run('search', ['count']), 1);
      expect(rt.loadCount, 3);
    });

    test('a wedged worker is killed immediately after the kill delay; its '
        'runtime is left to the finalizer and counted', () async {
      final clock = FakeClock();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, clock: clock)
        ..stallNextWorkerForTesting(
          WorkerStall(
            beforeCall: const Duration(hours: 1),
            spin: true,
            reached: signals.port,
          ),
        );
      await rt.load();
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      final unconfirmed = AbandonedWorkers.unconfirmed;
      final call = rt.call('search', ['count']);
      await signals.waitFor('call');
      clock.advance(_thirty + _grace);
      await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      expect(rt.abandonedWorkersRunning, 1);
      // Killed before its next event, but it never finishes this one.
      clock.advance(const Duration(seconds: 9));
      expect(rt.abandonedWorkersRunning, 1);
      clock.advance(const Duration(seconds: 1));
      await exited;
      await _eventually(() => rt.abandonedWorkersRunning == 0);
      expect(AbandonedWorkers.unconfirmed, unconfirmed + 1);
      expect(await rt.run('search', ['count']), 1);
    });

    test('a load stuck past its deadline is abandoned the same way', () async {
      final clock = FakeClock();
      final o = RecordingObserver();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, clock: clock, observer: o)
        ..stallNextWorkerForTesting(
          WorkerStall(
            beforeLoad: const Duration(hours: 1),
            spin: true,
            reached: signals.port,
          ),
        );
      final load = rt.load();
      await signals.waitFor('load');
      final isolate = rt.workerIsolate!;
      final exited = _exitOf(isolate);
      clock.advance(const Duration(seconds: 10));
      expect(rt.state, PluginRuntimeState.loading);
      clock.advance(_grace);
      await expectLater(load, throwsA(_fault(PluginFaultReason.timeout)));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(o.faults.single.workerAbandoned, isTrue);
      expect(o.faults.single.duringLoad, isTrue);
      clock.advance(pluginAbandonedWorkerKillDelay);
      await exited;
      await _eventually(() => rt.abandonedWorkersRunning == 0);
      expect(await rt.run('search', ['count']), 1);
    });

    test('a user cancel the worker never confirms is abandoned too, with '
        'the cancel outcome and no fault', () async {
      final clock = FakeClock();
      final o = RecordingObserver();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, clock: clock, observer: o)
        ..stallNextWorkerForTesting(
          WorkerStall(
            beforeCall: const Duration(hours: 1),
            spin: true,
            reached: signals.port,
          ),
        );
      await rt.load();
      final exited = _exitOf(rt.workerIsolate!);
      final call = rt.call('search', ['count']);
      await signals.waitFor('call');
      rt.cancel(rt.activeCallId!);
      clock.advance(_grace);
      await expectLater(call, throwsA(isA<PluginCallCancelled>()));
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(o.faults, isEmpty);
      clock.advance(pluginAbandonedWorkerKillDelay);
      await exited;
    });

    test('at most $pluginMaxAbandonedWorkers abandoned workers of a plugin '
        'may run: a further load is refused until they exit', () async {
      final clock = FakeClock();
      final signals = StallSignals();
      addTearDown(signals.close);
      final rt = _runtime(_modes, clock: clock);
      final exits = <Future<void>>[];
      for (var i = 0; i < pluginMaxAbandonedWorkers; i++) {
        rt.stallNextWorkerForTesting(
          WorkerStall(
            beforeCall: const Duration(hours: 1),
            spin: true,
            reached: signals.port,
          ),
        );
        await rt.load();
        exits.add(_exitOf(rt.workerIsolate!));
        final call = rt.call('search', ['count']);
        await signals.waitFor('call', i + 1);
        // Only this call's deadline and grace are due (the kill delay of
        // the earlier worker is 10 s after its own abandonment).
        clock.advance(_thirty + _grace);
        await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
      }
      expect(rt.abandonedWorkersRunning, pluginMaxAbandonedWorkers);
      await expectLater(
        rt.load(),
        throwsA(_fault(PluginFaultReason.runtimeError)),
      );
      expect(rt.state, PluginRuntimeState.unloaded);
      expect(rt.workerIsolate, isNull);
      clock.advance(pluginAbandonedWorkerKillDelay);
      await Future.wait(exits);
      await _eventually(() => rt.abandonedWorkersRunning == 0);
      expect(await rt.run('search', ['count']), 1);
    });
  });

  group('dispose racing the watchdog', () {
    test(
      'dispose after the deadline fired, before the worker confirmed',
      () async {
        final clock = FakeClock();
        final o = RecordingObserver();
        final signals = StallSignals();
        addTearDown(signals.close);
        final rt =
            _runtime(
              _modes,
              limits: _endless,
              clock: clock,
              observer: o,
              exitGrace: const Duration(milliseconds: 100),
            )..stallNextWorkerForTesting(
              WorkerStall(
                beforeCall: const Duration(hours: 1),
                spin: true,
                reached: signals.port,
              ),
            );
        await rt.load();
        final exited = _exitOf(rt.workerIsolate!);
        final total = AbandonedWorkers.total;
        final call = rt.call('search', ['count']);
        await signals.waitFor('call');
        clock.advance(_thirty);
        final disposed = rt.dispose();
        await expectLater(call, throwsA(isA<PluginRuntimeDisposed>()));
        // The grace no longer abandons anything: dispose owns the teardown
        // (and kills the wedged worker after its exit grace).
        clock.advance(_grace + pluginAbandonedWorkerKillDelay);
        expect(await disposed, isFalse);
        await exited;
        expect(rt.state, PluginRuntimeState.disposed);
        expect(AbandonedWorkers.total, total);
        expect(o.faults, isEmpty);
      },
    );

    test('dispose during a host wait aborts its request, and the deadline '
        'never fires after dispose', () async {
      final clock = FakeClock();
      final d = HeldDispatcher();
      final rt = _runtime(_modes, clock: clock, dispatcher: d);
      await rt.load();
      final call = rt.call('search', ['wait']);
      await d.waitFor(1);
      final disposed = rt.dispose();
      await expectLater(call, throwsA(isA<PluginRuntimeDisposed>()));
      expect(d.requests.single.cancellation.isCancelled, isTrue);
      clock.advance(const Duration(minutes: 1));
      expect(clock.pending, 0);
      expect(await disposed, isTrue);
    });

    test(
      'dispose after abandonment does not wait for the abandoned worker',
      () async {
        final clock = FakeClock();
        final signals = StallSignals();
        addTearDown(signals.close);
        final rt = _runtime(_modes, clock: clock)
          ..stallNextWorkerForTesting(
            WorkerStall(
              beforeCall: const Duration(hours: 1),
              spin: true,
              reached: signals.port,
            ),
          );
        await rt.load();
        final exited = _exitOf(rt.workerIsolate!);
        final call = rt.call('search', ['count']);
        await signals.waitFor('call');
        clock.advance(_thirty + _grace);
        await expectLater(call, throwsA(_fault(PluginFaultReason.timeout)));
        expect(await rt.dispose(), isTrue);
        clock.advance(pluginAbandonedWorkerKillDelay);
        await exited;
      },
    );
  });

  test('a runaway plugin does not hold up another plugin\'s calls', () async {
    final clockA = FakeClock();
    final a = RecordingObserver();
    final b = RecordingObserver();
    final signals = StallSignals();
    addTearDown(signals.close);
    final runaway = _runtime(
      _modes,
      limits: _endless,
      clock: clockA,
      observer: a,
    )..stallNextWorkerForTesting(WorkerStall(reached: signals.port));
    final other = _runtime(_modes, observer: b);
    await runaway.load();
    await other.load();
    final spinning = runaway.call('search', ['loop']);
    await signals.waitFor('call');
    for (var i = 1; i <= 5; i++) {
      expect(await other.call('search', ['count']), i);
    }
    // Every call of the other plugin started and ended while the runaway
    // call was still in flight (it has not ended).
    expect(b.events.where((e) => e.startsWith('end')), hasLength(5));
    expect(a.events.where((e) => e.startsWith('end')), isEmpty);
    expect(runaway.state, PluginRuntimeState.busy);
    clockA.advance(_thirty);
    await expectLater(spinning, throwsA(_fault(PluginFaultReason.timeout)));
    expect(b.faults, isEmpty);
  });

  test('the test seams are not part of the public API', () {
    final barrel = File.fromUri(
      Isolate.resolvePackageUriSync(
        Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
      )!,
    ).readAsStringSync();
    expect(
      barrel,
      contains(
        "export 'src/runtime/plugin_runtime.dart' hide "
        'PluginRuntimeTesting;',
      ),
    );
    expect(barrel, isNot(contains('plugin_worker.dart')));
  });
}

/// How many iterations of the bundle's `spin()` cost about [target] of
/// thread CPU time, measured by the shim in a sandbox on this thread.
int _calibrate(Duration target) {
  final sb = QuickJsSandbox.create(cpuBudget: const Duration(seconds: 30));
  try {
    final defined = sb.eval(
      'function spin(n) { var x = 0; for (var i = 0; i < n; i++) '
      '{ x += i; } return x; }',
    );
    expect(defined.code, GOLPO_QJS_OK);
    const probe = 2000000;
    final costs = <double>[];
    for (var i = 0; i < 3; i++) {
      final before = sb.cpuUsed;
      sb.call('spin', jsonEncode([probe]));
      final used = sb.cpuUsed - before;
      costs.add(used.inMicroseconds / probe);
    }
    costs.sort();
    final perIteration = costs[1];
    return (target.inMicroseconds / perIteration).round();
  } finally {
    sb.free();
  }
}
