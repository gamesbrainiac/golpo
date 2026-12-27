// The plugin call scheduler (task 2.8 of add-plugin-runtime): the
// per-plugin serial queue (1 running, 4 waiting, then `rate-limited`),
// cross-plugin concurrency, cancellation of queued and running calls, fault
// counting in a sliding 10 minute window, suspension and resume, and the
// lifecycle of installed plugins (update, removal, dispose), against real
// QuickJS.
//
// Determinism: the queue wait, deadlines and the fault window run on a fake
// clock the test advances; host requests are answered only when the test
// says so; waits are on events (observer events, host requests, stall
// signals, futures, isolate exits), never on fixed real-time delays.
// [_eventually] polls a counter only after the event that changes it has
// been awaited.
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

/// Small and fast: a runaway call hits its CPU budget quickly.
const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 300),
);

/// A CPU budget no test reaches: only a cancel stops a loop.
const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// `count` and `tags` are globals that survive calls on the same runtime
/// and reset on a fresh one.
const _modes = '''
var count = 0;
var tags = [];
async function search(mode, arg) {
  count++;
  switch (mode) {
    case 'count': return count;
    case 'tag': tags.push(arg); return tags.join(',');
    case 'loop': while (true) {}
    case 'huge': return 'y'.repeat(3 * 1024 * 1024);
    case 'cyclic': { const o = {}; o.self = o; return o; }
    case 'throw': throw new Error('boom');
    case 'reject': return Promise.reject(new Error('nope'));
    case 'code': { const e = new Error('coded'); e.code = arg; e.retryAfterSeconds = 5; throw e; }
    case 'pluginError': throw host.PluginError(arg, 'coded', { retryAfterSeconds: 5 });
    case 'wait': return await host.fetch('w');
    case 'waitThenThrow': { await host.fetch('t'); throw new Error('late boom'); }
  }
  return 'unknown ' + mode;
}
async function getDetails(id) { return 'v1:' + count; }
async function getDownload(id) { return await host.fetch('d'); }
''';

const _searchAndSource = {PluginCapability.search, PluginCapability.source};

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

/// Answers host requests (of every plugin) only when the test says so.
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

  /// Completes when [pluginId] has made [count] requests in all; returns
  /// the last one.
  Future<HostRequest> waitFor(String pluginId, [int count = 1]) async {
    if (of(pluginId).length < count) {
      await _arrived.stream.firstWhere((_) => of(pluginId).length >= count);
    }
    return of(pluginId)[count - 1];
  }
}

final class RecordingObserver extends PluginCallObserver {
  final events = <String>[];
  final faults = <PluginFaultEvent>[];
  final _seen = StreamController<String>.broadcast();

  void _add(String e) {
    events.add(e);
    _seen.add(e);
  }

  /// Call ids in the order their calls started.
  final started = <int>[];

  @override
  void callStarted(int callId, String entryPoint) {
    started.add(callId);
    _add('start $entryPoint');
  }

  @override
  void callEnded(int callId) => _add('end');

  @override
  void faulted(PluginFaultEvent event) {
    faults.add(event);
    _add('fault ${event.reason.wireName}');
  }

  int count(String event) => events.where((e) => e == event).length;

  /// Completes when [event] has been seen [times] times in all.
  Future<void> waitFor(String event, [int times = 1]) async {
    if (count(event) >= times) return;
    await _seen.stream.firstWhere((_) => count(event) >= times);
  }
}

/// A [SuspensionStore] that records what it is asked to do.
final class FakeSuspensionStore implements SuspensionStore {
  final stored = <String, PluginSuspension>{};
  final log = <String>[];

  @override
  Future<PluginSuspension?> read(String pluginId) async {
    log.add('read $pluginId');
    return stored[pluginId];
  }

  @override
  Future<void> write(PluginSuspension suspension) async {
    log.add('write ${suspension.pluginId} ${suspension.reason.wireName}');
    stored[suspension.pluginId] = suspension;
  }

  @override
  Future<void> remove(String pluginId) async {
    log.add('remove $pluginId');
    stored.remove(pluginId);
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

final class _Harness {
  _Harness({
    SuspensionStore? store,
    this.abandonedKillDelay = pluginAbandonedWorkerKillDelay,
  }) {
    scheduler = PluginScheduler(
      store: store,
      clock: clock,
      wallClock: () => DateTime.utc(2026, 12, 10),
      observerFor: (id) => observers.putIfAbsent(id, RecordingObserver.new),
      onSuspended: suspended.add,
      runtimeFactory: (bundle, observer) {
        final rt = PluginRuntime(
          bundle,
          limits: limits[bundle.pluginId] ?? _fast,
          hostDispatcher: dispatcher,
          observer: observer,
          clock: clock,
          abandonedKillDelay: abandonedKillDelay,
          signInFlavour: SignInFlavour.open,
        );
        runtimes.putIfAbsent(bundle.pluginId, () => []).add(rt);
        return rt;
      },
      signInFlavour: SignInFlavour.open,
    );
    addTearDown(scheduler.dispose);
  }

  final Duration abandonedKillDelay;
  final clock = FakeClock();
  final dispatcher = HeldDispatcher();
  final observers = <String, RecordingObserver>{};
  final runtimes = <String, List<PluginRuntime>>{};
  final limits = <String, SandboxLimits>{};
  final suspended = <PluginSuspension>[];
  late final PluginScheduler scheduler;

  RecordingObserver obs(String id) => observers[id]!;
  PluginRuntime rt(String id) => runtimes[id]!.last;

  /// Installs a plugin running [source]; returns its id.
  Future<String> install(
    String source, {
    Set<PluginCapability> capabilities = const {PluginCapability.search},
    SandboxLimits? sandbox,
    String? id,
  }) async {
    final bundle = _bundle(source, capabilities: capabilities, id: id);
    if (sandbox != null) limits[bundle.pluginId] = sandbox;
    await scheduler.register(bundle);
    return bundle.pluginId;
  }

  Future<Object?> call(
    String id,
    String mode, {
    Object? arg,
    CallCancellation? cancellation,
  }) => _settle(
    scheduler.call(id, 'search', args: [mode, arg], cancellation: cancellation),
  );
}

PluginBundle _bundle(
  String source, {
  Set<PluginCapability> capabilities = const {PluginCapability.search},
  String? id,
}) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync(source);
  return PluginBundle(
    pluginId: id ?? 'test.scheduler.$_n',
    capabilities: capabilities,
    bundlePath: file.path,
    sha256: _sha(file.readAsBytesSync()),
    // Grants `host.fetch`.
    networkDomains: const ['example.org'],
  );
}

/// Turns [f] into a future of its value or its error, attached at once so
/// an early failure is never an unhandled error.
Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

Future<void> _exitOf(Isolate isolate) {
  final port = ReceivePort();
  isolate.addOnExitListener(port.sendPort);
  return port.first.then((_) => port.close());
}

Future<void> _eventually(bool Function() condition) async {
  for (var i = 0; i < 2000 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue);
}

TypeMatcher<PluginFault> _fault(PluginFaultReason reason) =>
    isA<PluginFault>().having((f) => f.reason, 'reason', reason);

final _queueFull = isA<PluginRateLimited>()
    .having((e) => e.reason, 'reason', RateLimitReason.queueFull)
    .having((e) => e.code, 'code', 'rate-limited')
    .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 1);

TypeMatcher<PluginSuspended> _suspended([
  SuspensionReason reason = SuspensionReason.repeatedFaults,
]) => isA<PluginSuspended>().having((e) => e.reason, 'reason', reason);

/// Whether [f] has completed, after letting pending events run.
Future<bool> _isDone(Future<Object?> f) async {
  var done = false;
  unawaited(f.whenComplete(() => done = true));
  await Future<void>.delayed(Duration.zero);
  return done;
}

const _window = Duration(minutes: 10);
const _ms = Duration(milliseconds: 1);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-scheduler-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  test('limits come from policy.dart', () {
    expect(pluginMaxQueuedCalls, 4);
    expect(pluginFaultSuspendThreshold, 5);
    expect(pluginFaultWindow, _window);
    expect(pluginQueueWaitLimit, const Duration(seconds: 60));
    expect(pluginQueueRetryAfterSeconds, 1);
  });

  group('serial queue per plugin', () {
    test(
      'one call runs at a time and waiting calls run in FIFO order',
      () async {
        final h = _Harness();
        final id = await h.install(_modes);
        final first = h.call(id, 'wait');
        final req = await h.dispatcher.waitFor(id);
        final queued = [for (var i = 1; i <= 4; i++) h.call(id, 'tag', arg: i)];
        expect(h.scheduler.queuedCalls(id), 4);
        expect(h.obs(id).count('start search'), 1, reason: 'nothing else ran');
        h.dispatcher.answer(req, 'first');
        expect(await first, 'first');
        expect(await Future.wait(queued), ['1', '1,2', '1,2,3', '1,2,3,4']);
        expect(h.obs(id).count('start search'), 5);
        expect(h.rt(id).loadCount, 1);
      },
    );

    test('with one call running and 4 waiting, the 6th call fails at once '
        'with rate-limited, without reaching the runtime', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final first = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final queued = [for (var i = 0; i < 4; i++) h.call(id, 'count')];
      // The 6th call (and any further one) is refused while nothing moved.
      expect(await h.call(id, 'count'), _queueFull);
      expect(await h.call(id, 'count'), _queueFull);
      expect(h.scheduler.queuedCalls(id), 4);
      expect(h.obs(id).count('start search'), 1);
      expect(h.obs(id).faults, isEmpty, reason: 'a refusal is not a fault');
      h.dispatcher.answer(req, 'ok');
      await first;
      // A slot freed: the next call is accepted again.
      await h.obs(id).waitFor('start search', 2);
      final again = h.call(id, 'count');
      expect(h.scheduler.queuedCalls(id), 4);
      expect(await Future.wait([...queued, again]), [2, 3, 4, 5, 6]);
    });

    test(
      'the first call counts as running while it loads the runtime',
      () async {
        final h = _Harness();
        final id = await h.install(_modes);
        final calls = [for (var i = 0; i < 5; i++) h.call(id, 'count')];
        expect(h.rt(id).state, PluginRuntimeState.loading);
        expect(h.scheduler.queuedCalls(id), 4);
        expect(await h.call(id, 'count'), _queueFull);
        expect(await Future.wait(calls), [1, 2, 3, 4, 5]);
      },
    );

    test('a call\'s deadline starts when it starts running, not while it '
        'waits', () async {
      final h = _Harness();
      final id = await h.install(_modes, capabilities: _searchAndSource);
      final download = _settle(
        h.scheduler.call(id, 'getDownload', args: ['b']),
      );
      final req = await h.dispatcher.waitFor(id);
      final search = h.call(id, 'wait');
      h.clock.advance(const Duration(seconds: 50));
      h.dispatcher.answer(req, 'file');
      expect(await download, 'file');
      await h.dispatcher.waitFor(id, 2);
      final callId = h.obs(id).started.last;
      final deadline = h.scheduler.deadlineOf(id, callId)!;
      expect(deadline.limit, pluginCallDeadline);
      expect(deadline.remaining, pluginCallDeadline);
      h.clock.advance(pluginCallDeadline);
      expect(await search, _fault(PluginFaultReason.timeout));
    });

    test('a call that waits $pluginQueueWaitLimit without starting fails '
        'with rate-limited reason queue-wait', () async {
      final h = _Harness();
      final id = await h.install(_modes, capabilities: _searchAndSource);
      // getDownload's 120 s deadline outlasts the queue wait.
      final download = _settle(
        h.scheduler.call(id, 'getDownload', args: ['b']),
      );
      final req = await h.dispatcher.waitFor(id);
      final waiting = h.call(id, 'count');
      h.clock.advance(pluginQueueWaitLimit - _ms);
      expect(await _isDone(waiting), isFalse);
      h.clock.advance(_ms);
      expect(
        await waiting,
        isA<PluginRateLimited>()
            .having((e) => e.reason, 'reason', RateLimitReason.queueWait)
            .having((e) => e.retryAfterSeconds, 'retry', 1),
      );
      expect(h.scheduler.queuedCalls(id), 0);
      h.dispatcher.answer(req, 'file');
      expect(await download, 'file');
      expect(h.obs(id).count('start search'), 0, reason: 'never delivered');
      expect(h.obs(id).faults, isEmpty);
    });

    test('an undeclared entry point or non-JSON arguments fail before '
        'anything is queued; an unknown plugin is not installed', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      expect(
        await _settle(h.scheduler.call(id, 'acquire')),
        isA<ArgumentError>(),
      );
      expect(
        await _settle(h.scheduler.call(id, 'search', args: [Object()])),
        isA<JsonUnsupportedObjectError>(),
      );
      expect(
        await _settle(h.scheduler.call('no.such.plugin', 'search')),
        isA<PluginNotInstalled>(),
      );
      expect(h.rt(id).state, PluginRuntimeState.unloaded);
    });
  });

  group('cancellation', () {
    test('a queued call is removed without running', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final first = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final token = CallCancellation();
      final cancelled = h.call(id, 'tag', arg: 'x', cancellation: token);
      final next = h.call(id, 'tag', arg: 'y');
      token.cancel();
      expect(await cancelled, isA<PluginCallCancelled>());
      expect(h.scheduler.queuedCalls(id), 1);
      h.dispatcher.answer(req, 'ok');
      await first;
      expect(await next, 'y', reason: 'the cancelled call never ran');
      expect(h.obs(id).count('start search'), 2);
      expect(h.obs(id).faults, isEmpty);
    });

    test('a running call is cancelled through the runtime and the queue '
        'moves on', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final token = CallCancellation();
      final running = h.call(id, 'wait', cancellation: token);
      final req = await h.dispatcher.waitFor(id);
      final next = h.call(id, 'count');
      token.cancel();
      expect(await running, isA<PluginCallCancelled>());
      expect(req.cancellation.isCancelled, isTrue, reason: 'fetch aborted');
      expect(
        await next,
        2,
        reason: 'same runtime: it was waiting, not running',
      );
      expect(h.rt(id).loadCount, 1);
      expect(h.obs(id).faults, isEmpty, reason: 'a cancel is not a fault');
      // A late answer is discarded.
      h.dispatcher.answer(req, 'late');
      expect(await h.call(id, 'count'), 3);
    });

    test('a call cancelled while its runtime loads is not delivered', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final token = CallCancellation();
      final call = h.call(id, 'count', cancellation: token);
      final next = h.call(id, 'count');
      expect(h.rt(id).state, PluginRuntimeState.loading);
      token.cancel();
      expect(await call, isA<PluginCallCancelled>());
      expect(await next, 1, reason: 'the cancelled call never ran');
      expect(h.obs(id).count('start search'), 1);
    });

    test('an already cancelled token fails at once', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final token = CallCancellation()..cancel();
      expect(
        await h.call(id, 'count', cancellation: token),
        isA<PluginCallCancelled>(),
      );
      expect(h.rt(id).state, PluginRuntimeState.unloaded);
    });
  });

  group('cross-plugin concurrency', () {
    test('a plugin blocked on the host and a runaway plugin do not delay '
        'another plugin', () async {
      final h = _Harness();
      final blocked = await h.install(_modes);
      final runaway = await h.install(_modes, sandbox: _endless);
      final other = await h.install(_modes);
      final signals = StallSignals();
      addTearDown(signals.close);

      final waiting = h.call(blocked, 'wait');
      final req = await h.dispatcher.waitFor(blocked);

      // Load the runaway plugin, then make its next worker signal just
      // before plugin code runs.
      expect(await h.call(runaway, 'count'), 1);
      await h.scheduler.unloadIfIdle(runaway);
      h
          .rt(runaway)
          .stallNextWorkerForTesting(WorkerStall(reached: signals.port));
      final token = CallCancellation();
      final spinning = h.call(runaway, 'loop', cancellation: token);
      await signals.waitFor('call');

      // Both are mid-call; the third plugin's calls still go through.
      expect(await h.call(other, 'count'), 1);
      expect(await h.call(other, 'tag', arg: 'z'), 'z');
      expect(h.scheduler.stateOf(blocked), PluginRuntimeState.busy);
      expect(h.scheduler.stateOf(runaway), PluginRuntimeState.busy);
      expect(await _isDone(waiting), isFalse);
      expect(await _isDone(spinning), isFalse);

      token.cancel();
      expect(await spinning, isA<PluginCallCancelled>());
      h.dispatcher.answer(req, 'done');
      expect(await waiting, 'done');
    });

    test(
      'a plugin faulting until suspension does not affect another',
      () async {
        final h = _Harness();
        final bad = await h.install(_modes);
        final good = await h.install(_modes);
        for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
          expect(
            await h.call(bad, 'throw'),
            _fault(PluginFaultReason.exception),
          );
          expect(await h.call(good, 'count'), i + 1);
        }
        expect(h.scheduler.suspensionOf(bad), isNotNull);
        expect(h.scheduler.suspensionOf(good), isNull);
        expect(await h.call(good, 'count'), pluginFaultSuspendThreshold + 1);
      },
    );
  });

  group('fault counting', () {
    test('an Error that only imitates a taxonomy error is a fault and '
        'counts', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        expect(
          await h.call(id, 'code', arg: 'network'),
          _fault(PluginFaultReason.exception),
        );
      }
      expect(h.scheduler.suspensionOf(id), isNotNull);
      expect(h.obs(id).faults, hasLength(pluginFaultSuspendThreshold));
    });

    test('a host.PluginError with code plugin-fault or an unknown code is a '
        'fault and counts', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        expect(
          await h.call(id, 'pluginError', arg: i.isEven ? 'plugin-fault' : 'x'),
          _fault(PluginFaultReason.exception),
        );
      }
      expect(h.scheduler.suspensionOf(id), isNotNull);
    });

    test('4 faults, then one exactly 10 minutes after the first, do not '
        'suspend; a 5th within the window does', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (var i = 0; i < 4; i++) {
        await h.call(id, 'throw');
      }
      h.clock.advance(_window);
      await h.call(id, 'throw');
      expect(h.scheduler.suspensionOf(id), isNull);
      // Window now holds 1 fault; 3 more make 4, still not suspended.
      for (var i = 0; i < 3; i++) {
        await h.call(id, 'throw');
      }
      expect(h.scheduler.suspensionOf(id), isNull);
      expect(await h.call(id, 'count'), 9);
      await h.call(id, 'throw');
      expect(h.scheduler.suspensionOf(id), isNotNull);
    });

    test('5 faults just inside 10 minutes suspend', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (var i = 0; i < 4; i++) {
        await h.call(id, 'throw');
      }
      h.clock.advance(_window - _ms);
      expect(h.scheduler.suspensionOf(id), isNull);
      expect(await h.call(id, 'throw'), _fault(PluginFaultReason.exception));
      final s = h.scheduler.suspensionOf(id)!;
      expect(s.reason, SuspensionReason.repeatedFaults);
      expect(s.faults, hasLength(5));
    });

    test('limit faults, refused output and exceptions all count', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      expect(await h.call(id, 'loop'), _fault(PluginFaultReason.cpuLimit));
      expect(await h.call(id, 'huge'), _fault(PluginFaultReason.outputLimit));
      expect(
        await h.call(id, 'cyclic'),
        _fault(PluginFaultReason.invalidOutput),
      );
      expect(await h.call(id, 'reject'), _fault(PluginFaultReason.exception));
      expect(h.scheduler.suspensionOf(id), isNull);
      expect(
        await h.call(id, 'code', arg: 'plugin-fault'),
        _fault(PluginFaultReason.exception),
      );
      expect(h.scheduler.suspensionOf(id)!.faults.map((e) => e.reason), [
        PluginFaultReason.cpuLimit,
        PluginFaultReason.outputLimit,
        PluginFaultReason.invalidOutput,
        PluginFaultReason.exception,
        PluginFaultReason.exception,
      ]);
    });

    test('load faults count', () async {
      final h = _Harness();
      final id = await h.install('function search() {}');
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        expect(
          await h.call(id, 'count'),
          _fault(PluginFaultReason.missingEntryPoint),
        );
      }
      expect(h.scheduler.suspensionOf(id), isNotNull);
      expect(h.obs(id).faults.every((e) => e.duringLoad), isTrue);
    });

    test('deliberate taxonomy errors, rate-limited refusals and user '
        'cancels do not count', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (final code in [
        'auth-required',
        'not-entitled',
        'rate-limited',
        'network',
      ]) {
        for (var i = 0; i < 2; i++) {
          expect(
            await h.call(id, 'pluginError', arg: code),
            isA<PluginReportedError>().having((e) => e.code, 'code', code),
          );
        }
      }
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        final token = CallCancellation();
        final call = h.call(id, 'wait', cancellation: token);
        await h.dispatcher.waitFor(id, i + 1);
        final more = [for (var j = 0; j < 5; j++) h.call(id, 'count')];
        expect(await more.last, _queueFull);
        token.cancel();
        expect(await call, isA<PluginCallCancelled>());
        await Future.wait(more);
      }
      expect(h.obs(id).faults, isEmpty, reason: 'not faults at all');
      expect(h.scheduler.suspensionOf(id), isNull);
      expect(await h.call(id, 'count'), isA<int>());
    });
  });

  group('suspension', () {
    test('the 5th fault suspends: the faulting call keeps its fault, queued '
        'calls and new calls fail suspended, the runtime is freed and the '
        'suspension is published', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final changes = <PluginSuspensionChange>[];
      final sub = h.scheduler.suspensionChanges.listen(changes.add);
      addTearDown(sub.cancel);
      for (var i = 0; i < 4; i++) {
        await h.call(id, 'throw');
      }
      final fifth = h.call(id, 'waitThenThrow');
      final req = await h.dispatcher.waitFor(id);
      final queued = [h.call(id, 'count'), h.call(id, 'count')];
      final isolate = h.rt(id).workerIsolate!;
      final exited = _exitOf(isolate);
      h.dispatcher.answer(req, 'go');
      expect(await fifth, _fault(PluginFaultReason.exception));
      for (final q in queued) {
        expect(await q, _suspended());
      }
      expect(await h.call(id, 'count'), _suspended());
      await exited;
      await _eventually(
        () => h.scheduler.stateOf(id) == PluginRuntimeState.suspended,
      );
      expect(h.rt(id).workerIsolate, isNull);
      expect(h.suspended.single.pluginId, id);
      expect(h.suspended.single.reason, SuspensionReason.repeatedFaults);
      expect(h.suspended.single.since, DateTime.utc(2026, 12, 10));
      expect(
        const PluginSuspended(SuspensionReason.repeatedFaults).status,
        'paused',
      );
      expect(changes.single.suspension, same(h.suspended.single));
      expect(h.obs(id).count('start search'), 5, reason: 'queued never ran');
    });

    test('resume clears the window and the next call loads a fresh '
        'runtime', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final changes = <PluginSuspensionChange>[];
      final sub = h.scheduler.suspensionChanges.listen(changes.add);
      addTearDown(sub.cancel);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        await h.call(id, 'throw');
      }
      expect(await h.scheduler.resume(id), isTrue);
      expect(await h.scheduler.resume(id), isFalse);
      expect(h.scheduler.suspensionOf(id), isNull);
      expect(h.scheduler.stateOf(id), PluginRuntimeState.unloaded);
      expect(await h.call(id, 'count'), 1, reason: 'fresh global state');
      // The window starts empty: 4 more faults do not suspend.
      for (var i = 0; i < 4; i++) {
        await h.call(id, 'throw');
      }
      expect(h.scheduler.suspensionOf(id), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(changes.map((c) => c.resumed), [false, true]);
    });

    test('a fault suspension is never stored and ends with the app; a '
        'credit-drop suspension is stored and applies at the next '
        'start', () async {
      final store = FakeSuspensionStore();
      final h = _Harness(store: store);
      final faulty = await h.install(_modes, id: 'test.scheduler.faulty');
      final spender = await h.install(_modes, id: 'test.scheduler.spender');
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        await h.call(faulty, 'throw');
      }
      await h.scheduler.suspend(
        spender,
        SuspensionReason.unexplainedCreditDrop,
      );
      expect(h.scheduler.suspensionOf(faulty), isNotNull);
      expect(store.stored.keys, [spender]);
      expect(store.log.where((l) => l.startsWith('write')), [
        'write $spender unexplained-credit-drop',
      ]);
      await h.scheduler.dispose();

      // The app restarts with the same store.
      final restarted = _Harness(store: store);
      await restarted.scheduler.register(_bundle(_modes, id: faulty));
      await restarted.scheduler.register(_bundle(_modes, id: spender));
      expect(restarted.scheduler.suspensionOf(faulty), isNull);
      expect(await restarted.call(faulty, 'count'), 1);
      expect(
        restarted.scheduler.suspensionOf(spender)?.reason,
        SuspensionReason.unexplainedCreditDrop,
      );
      expect(
        restarted.scheduler.stateOf(spender),
        PluginRuntimeState.suspended,
      );
      expect(
        await restarted.call(spender, 'count'),
        _suspended(SuspensionReason.unexplainedCreditDrop),
      );
      expect(restarted.runtimes[spender]!.single.loadCount, 0);

      expect(await restarted.scheduler.resume(spender), isTrue);
      expect(store.stored, isEmpty);
      expect(await restarted.call(spender, 'count'), 1);
    });

    test('suspending a plugin mid-call stops the call and its queue', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final running = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final queued = h.call(id, 'count');
      final suspending = h.scheduler.suspend(
        id,
        SuspensionReason.unexplainedCreditDrop,
      );
      const reason = SuspensionReason.unexplainedCreditDrop;
      expect(await running, _suspended(reason));
      expect(await queued, _suspended(reason));
      expect(req.cancellation.isCancelled, isTrue);
      await suspending;
      expect(h.scheduler.stateOf(id), PluginRuntimeState.suspended);
      expect(h.obs(id).faults, isEmpty);
    });

    test('the in-memory store keeps a suspension across schedulers', () async {
      final store = InMemorySuspensionStore();
      final h = _Harness(store: store);
      final id = await h.install(_modes);
      await h.scheduler.suspend(id, SuspensionReason.unexplainedCreditDrop);
      expect(
        (await store.read(id))?.reason,
        SuspensionReason.unexplainedCreditDrop,
      );
      expect(await h.scheduler.resume(id), isTrue);
      expect(await store.read(id), isNull);
    });
  });

  group('runtime-discarding faults', () {
    test('queued calls proceed on a fresh runtime after a fault that '
        'discarded the runtime', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      expect(await h.call(id, 'count'), 1);
      final held = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final loop = h.call(id, 'loop');
      final after = [h.call(id, 'count'), h.call(id, 'tag', arg: 'a')];
      h.dispatcher.answer(req, 'ok');
      expect(await held, 'ok');
      expect(await loop, _fault(PluginFaultReason.cpuLimit));
      expect(h.obs(id).faults.single.runtimeDiscarded, isTrue);
      // count was 3 before the loop; a fresh runtime starts from 0.
      expect(await Future.wait(after), [1, 'a']);
      expect(h.rt(id).loadCount, 2);
    });
  });

  group('installed plugins', () {
    test('an update lets the running call finish on the old version, fails '
        'the waiting calls and runs later calls on the new one', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final running = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final queued = [h.call(id, 'count'), h.call(id, 'count')];
      final v2 = _bundle(_modes.replaceAll("'v1:'", "'v2:'"), id: id);
      final replaced = h.scheduler.replace(v2);
      for (final q in queued) {
        expect(await q, isA<PluginReplaced>());
      }
      final later = _settle(h.scheduler.call(id, 'getDetails', args: ['b']));
      expect(await _isDone(replaced), isFalse, reason: 'old call still runs');
      h.dispatcher.answer(req, 'old');
      expect(await running, 'old');
      await replaced;
      expect(h.runtimes[id]!.first.state, PluginRuntimeState.disposed);
      expect(await later, 'v2:0', reason: 'fresh v2 runtime');
    });

    test('an update reports the moment between the versions: after the '
        'running call, before any new one, at once when none runs', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      final order = <String>[];
      final running = h
          .call(id, 'wait')
          .whenComplete(() => order.add('old ended'));
      final req = await h.dispatcher.waitFor(id);
      final replaced = h.scheduler.replace(
        _bundle(_modes, id: id),
        onSwitched: () {
          expect(h.runtimes[id]!.last.loadCount, 0, reason: 'nothing new ran');
          order.add('switched');
        },
      );
      final later = h.call(id, 'count').whenComplete(() => order.add('new'));
      await pumpEventQueue();
      expect(order, isEmpty, reason: 'the old call still runs');
      h.dispatcher.answer(req, 'old');
      await Future.wait([running, replaced, later]);
      expect(order, unorderedEquals(['old ended', 'switched', 'new']));
      expect(order.last, 'new');

      final idle = h.scheduler.replace(
        _bundle(_modes, id: id),
        onSwitched: () => order.add('again'),
      );
      expect(order.last, 'again');
      await idle;
    });

    test(
      'an update whose plugin is removed meanwhile never switches',
      () async {
        final h = _Harness();
        final id = await h.install(_modes);
        final running = h.call(id, 'wait');
        await h.dispatcher.waitFor(id);
        var switched = false;
        final replaced = h.scheduler.replace(
          _bundle(_modes, id: id),
          onSwitched: () => switched = true,
        );
        await h.scheduler.remove(id);
        expect(await running, isA<PluginNotInstalled>());
        await replaced;
        expect(switched, isFalse);
      },
    );

    test('an update keeps a suspension', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        await h.call(id, 'throw');
      }
      await h.scheduler.replace(_bundle(_modes, id: id));
      expect(h.scheduler.stateOf(id), PluginRuntimeState.suspended);
      expect(await h.call(id, 'count'), _suspended());
      expect(await h.scheduler.resume(id), isTrue);
      expect(await h.call(id, 'count'), 1);
    });

    test('removal stops the running call, fails the queue and later calls, '
        'and the worker exits', () async {
      final store = FakeSuspensionStore();
      final h = _Harness(store: store);
      final id = await h.install(_modes);
      final running = h.call(id, 'wait');
      final req = await h.dispatcher.waitFor(id);
      final queued = h.call(id, 'count');
      final exited = _exitOf(h.rt(id).workerIsolate!);
      await h.scheduler.remove(id);
      await exited;
      expect(await running, isA<PluginNotInstalled>());
      expect(await queued, isA<PluginNotInstalled>());
      expect(await h.call(id, 'count'), isA<PluginNotInstalled>());
      expect(req.cancellation.isCancelled, isTrue);
      expect(h.rt(id).state, PluginRuntimeState.disposed);
      expect(store.log.last, 'remove $id');
      expect(h.scheduler.pluginIds, isNot(contains(id)));
      expect(h.obs(id).faults, isEmpty);
      // Installing it again works.
      await h.scheduler.register(_bundle(_modes, id: id));
      expect(await h.call(id, 'count'), 1);
    });

    test('registering an installed id is refused', () async {
      final h = _Harness();
      final id = await h.install(_modes);
      await expectLater(
        h.scheduler.register(_bundle(_modes, id: id)),
        throwsStateError,
      );
    });

    test('dispose fails every pending call, leaves no worker running and '
        'refuses later use', () async {
      final h = _Harness();
      final a = await h.install(_modes);
      final b = await h.install(_modes);
      final runningA = h.call(a, 'wait');
      final queuedA = h.call(a, 'count');
      await h.dispatcher.waitFor(a);
      final loadingB = h.call(b, 'count');
      final exits = [_exitOf(h.rt(a).workerIsolate!)];
      expect(h.rt(b).state, PluginRuntimeState.loading);
      await h.scheduler.dispose();
      await Future.wait(exits);
      for (final f in [runningA, queuedA, loadingB]) {
        expect(await f, isA<PluginRuntimeDisposed>());
      }
      expect(h.rt(a).workerIsolate, isNull);
      expect(h.rt(b).workerIsolate, isNull);
      expect(h.rt(a).state, PluginRuntimeState.disposed);
      expect(h.rt(b).state, PluginRuntimeState.disposed);
      expect(await h.call(a, 'count'), isA<PluginRuntimeDisposed>());
      await expectLater(
        h.scheduler.register(_bundle(_modes)),
        throwsStateError,
      );
      await h.scheduler.dispose();
    });

    test('the abandoned-worker bound holds across an update', () async {
      // A long kill delay: the first abandoned worker must still be running
      // while the second call's deadline passes.
      const killDelay = Duration(hours: 2);
      final h = _Harness(abandonedKillDelay: killDelay);
      final id = await h.install(_modes);
      final signals = StallSignals();
      addTearDown(signals.close);
      final exits = <Future<void>>[];
      for (var i = 0; i < pluginMaxAbandonedWorkers; i++) {
        final rt = h.rt(id)
          ..stallNextWorkerForTesting(
            WorkerStall(
              beforeCall: const Duration(hours: 1),
              spin: true,
              reached: signals.port,
            ),
          );
        final call = h.call(id, 'count');
        await signals.waitFor('call', i + 1);
        exits.add(_exitOf(rt.workerIsolate!));
        h.clock.advance(pluginCallDeadline + pluginCancelGrace);
        expect(await call, _fault(PluginFaultReason.timeout));
      }
      expect(h.rt(id).abandonedWorkersRunning, pluginMaxAbandonedWorkers);
      // A new runtime object for the same id sees the same bound.
      await h.scheduler.replace(_bundle(_modes, id: id));
      expect(h.runtimes[id], hasLength(2));
      expect(h.rt(id).abandonedWorkersRunning, pluginMaxAbandonedWorkers);
      expect(await h.call(id, 'count'), _fault(PluginFaultReason.runtimeError));
      h.clock.advance(killDelay);
      await Future.wait(exits);
      await _eventually(() => h.rt(id).abandonedWorkersRunning == 0);
      expect(await h.call(id, 'count'), 1);
    });
  });

  group('seam for idle unload (task 2.9)', () {
    test('loaded runtimes report last use and idleness; only an idle one '
        'unloads', () async {
      final h = _Harness();
      final a = await h.install(_modes);
      final b = await h.install(_modes);
      expect(h.scheduler.loadedRuntimes, isEmpty);
      expect(await h.call(a, 'count'), 1);
      h.clock.advance(const Duration(minutes: 1));
      final held = h.call(b, 'wait');
      final req = await h.dispatcher.waitFor(b);
      final statuses = {
        for (final s in h.scheduler.loadedRuntimes) s.pluginId: s,
      };
      expect(statuses.keys, unorderedEquals([a, b]));
      expect(statuses[a]!.idle, isTrue);
      expect(statuses[b]!.idle, isFalse);
      expect(statuses[b]!.state, PluginRuntimeState.busy);
      expect(statuses[a]!.lastUsed, lessThan(statuses[b]!.lastUsed));
      expect(await h.scheduler.unloadIfIdle(b), isFalse);
      expect(await h.scheduler.unloadIfIdle(a), isTrue);
      expect(h.scheduler.statusOf(a)!.state, PluginRuntimeState.unloaded);
      expect(h.scheduler.loadedRuntimes.single.pluginId, b);
      h.dispatcher.answer(req, 'ok');
      expect(await held, 'ok');
      expect(await h.call(a, 'count'), 1, reason: 'reloaded on demand');
    });
  });
}
