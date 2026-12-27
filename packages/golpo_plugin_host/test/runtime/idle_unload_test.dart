// Idle unload and the cap of loaded runtimes (task 2.9 of add-plugin-runtime;
// plugin-sandbox spec, "Deterministic lifecycle": idle runtimes are unloaded
// after 5 minutes and reloaded on demand; design D4: at most 6 runtimes
// loaded, least recently used idle ones unloaded first), against real
// QuickJS.
//
// Determinism: idle time, queue waits and the fault window run on a fake
// clock the test advances; host requests are answered only when the test
// says so; no test sleeps in real time. [pumpEventQueue] only lets already
// triggered work finish.
import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 300),
);

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// `count` is a global: it survives calls on one runtime and resets on a
/// fresh one.
const _source = '''
var count = 0;
async function search(mode, arg) {
  count++;
  switch (mode) {
    case 'count': return count;
    case 'wait': return await host.fetch('w');
    case 'throw': throw new Error('boom');
  }
  return 'unknown ' + mode;
}
async function getDetails(id) { return count; }
async function getDownload(id) { return await host.fetch('d'); }
''';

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

  int get activeTimers => _timers.where((t) => t.isActive).length;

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

  void answer(HostRequest r, Object? value) {
    final c = _held[r]!;
    if (!c.isCompleted) c.complete(value);
  }

  Future<HostRequest> waitFor(String pluginId) async {
    if (of(pluginId).isEmpty) {
      await _arrived.stream.firstWhere((_) => of(pluginId).isNotEmpty);
    }
    return of(pluginId).first;
  }
}

final class _Harness {
  _Harness() {
    scheduler = PluginScheduler(
      clock: clock,
      wallClock: () => DateTime.utc(2026, 12, 10),
      runtimeFactory: (bundle, observer) {
        final rt = PluginRuntime(
          bundle,
          limits: _fast,
          hostDispatcher: dispatcher,
          observer: observer,
          clock: clock,
          signInFlavour: SignInFlavour.open,
        );
        loads.update(bundle.pluginId, (v) => v + 1, ifAbsent: () => 1);
        return rt;
      },
      signInFlavour: SignInFlavour.open,
    );
    addTearDown(scheduler.dispose);
  }

  final clock = FakeClock();
  final dispatcher = HeldDispatcher();
  final loads = <String, int>{};
  late final PluginScheduler scheduler;

  Future<void> install(String id) => scheduler.register(_bundle(id));

  Future<void> installAll(Iterable<String> ids) async {
    for (final id in ids) {
      await install(id);
    }
  }

  Future<Object?> call(String id, [String mode = 'count']) =>
      _settle(scheduler.call(id, 'search', args: [mode, null]));

  PluginRuntimeState state(String id) => scheduler.stateOf(id)!;

  /// Ids of the runtimes that hold a worker.
  Set<String> get loaded => {
    for (final s in scheduler.loadedRuntimes) s.pluginId,
  };

  /// Calls every plugin of [ids] in turn, a second apart, so their last use
  /// differs and follows the order of [ids].
  Future<void> touchInOrder(Iterable<String> ids) async {
    for (final id in ids) {
      expect(await call(id), isA<int>());
      await pumpEventQueue();
      clock.advance(const Duration(seconds: 1));
    }
  }

  /// Starts a call that waits on the host for each of [ids]; returns the
  /// call futures and their held host requests.
  Future<(List<Future<Object?>>, List<HostRequest>)> holdAll(
    Iterable<String> ids, {
    bool longDeadline = false,
  }) async {
    final calls = [
      for (final id in ids)
        longDeadline
            ? _settle(scheduler.call(id, 'getDownload', args: ['x']))
            : call(id, 'wait'),
    ];
    final requests = [for (final id in ids) await dispatcher.waitFor(id)];
    return (calls, requests);
  }
}

PluginBundle _bundle(String id) {
  final file = File('${_dir.path}/bundle-${_n++}.js')
    ..writeAsStringSync(_source);
  return PluginBundle(
    pluginId: id,
    capabilities: const {PluginCapability.search, PluginCapability.source},
    bundlePath: file.path,
    sha256: _sha(file.readAsBytesSync()),
    // Grants `host.fetch`.
    networkDomains: const ['example.org'],
  );
}

Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

Future<bool> _isDone(Future<Object?> f) async {
  var done = false;
  unawaited(f.whenComplete(() => done = true));
  await pumpEventQueue();
  return done;
}

const _five = Duration(minutes: 5);
const _ms = Duration(milliseconds: 1);
const _ids = ['p.a', 'p.b', 'p.c', 'p.d', 'p.e', 'p.f'];

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-idle-unload-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  test('limits come from policy.dart', () {
    expect(pluginIdleUnloadAfter, _five);
    expect(pluginMaxLoadedRuntimes, 6);
  });

  group('idle unload', () {
    test('a ready runtime is unloaded after exactly 5 minutes, not before, '
        'and the next call reloads it', () async {
      final h = _Harness();
      await h.install('p.a');
      expect(await h.call('p.a'), 1);
      await pumpEventQueue();
      expect(h.state('p.a'), PluginRuntimeState.ready);
      expect(h.scheduler.statusOf('p.a')!.idle, isTrue);

      h.clock.advance(_five - _ms);
      expect(h.state('p.a'), PluginRuntimeState.ready);
      h.clock.advance(_ms);
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
      expect(h.scheduler.loadedRuntimes, isEmpty);

      expect(await h.call('p.a'), 1, reason: 'reloaded transparently');
      expect(h.loads['p.a'], 1, reason: 'the same PluginRuntime object');
    });

    test('a call resets the idle time', () async {
      final h = _Harness();
      await h.install('p.a');
      await h.call('p.a');
      await pumpEventQueue();
      h.clock.advance(const Duration(minutes: 4));
      expect(await h.call('p.a'), 2);
      await pumpEventQueue();
      h.clock.advance(const Duration(minutes: 4, seconds: 59));
      expect(h.state('p.a'), PluginRuntimeState.ready);
      h.clock.advance(const Duration(seconds: 1));
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
    });

    test('a running call is never unloaded; the countdown starts when it '
        'ends', () async {
      final h = _Harness();
      await h.install('p.a');
      final slow = h.call('p.a', 'wait');
      final req = await h.dispatcher.waitFor('p.a');
      h.clock.advance(const Duration(seconds: 25));
      expect(h.state('p.a'), PluginRuntimeState.busy);
      h.dispatcher.answer(req, 'done');
      expect(await slow, 'done');
      await pumpEventQueue();
      h.clock.advance(_five - _ms);
      expect(h.state('p.a'), PluginRuntimeState.ready);
      h.clock.advance(_ms);
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
    });

    test('plugin globals are gone after the reload, the call still '
        'succeeds', () async {
      final h = _Harness();
      await h.install('p.a');
      expect(await h.call('p.a'), 1);
      expect(await h.call('p.a'), 2);
      await pumpEventQueue();
      h.clock.advance(_five);
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
      expect(await h.call('p.a'), 1);
    });

    test('a call arriving the moment the unload starts is not lost', () async {
      final h = _Harness();
      await h.install('p.a');
      await h.call('p.a');
      await pumpEventQueue();
      h.clock.advance(_five);
      // The unload has started (its worker may still be closing); the call
      // goes straight in.
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
      expect(await h.call('p.a'), 1);
      await pumpEventQueue();
      expect(h.state('p.a'), PluginRuntimeState.ready);
      // And a call made just before the deadline keeps it loaded.
      h.clock.advance(_five - _ms);
      final last = h.call('p.a');
      h.clock.advance(_ms);
      expect(await last, 2);
    });

    test('an unload resets neither the fault window nor a suspension, and '
        'a suspended runtime is not idle-unloaded', () async {
      final h = _Harness();
      await h.install('p.a');
      for (var i = 0; i < 2; i++) {
        expect(await h.call('p.a', 'throw'), isA<PluginFault>());
      }
      await pumpEventQueue();
      // A fault leaves the runtime unloaded; load it again, then idle it.
      expect(await h.call('p.a'), 3, reason: 'a fault keeps the runtime');
      await pumpEventQueue();
      h.clock.advance(_five);
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
      // 2 faults before the unload plus 3 after: the 5th within 10 minutes
      // suspends, so the unload reset nothing.
      for (var i = 0; i < 3; i++) {
        expect(await h.call('p.a', 'throw'), isA<PluginFault>());
      }
      expect(h.scheduler.suspensionOf('p.a'), isNotNull);
      await pumpEventQueue();
      h.clock.advance(_five * 3);
      expect(h.state('p.a'), PluginRuntimeState.suspended);
      expect(h.scheduler.suspensionOf('p.a'), isNotNull);
    });

    test('dispose cancels every timer', () async {
      final h = _Harness();
      await h.installAll(['p.a', 'p.b']);
      await h.call('p.a');
      await h.call('p.b');
      await pumpEventQueue();
      expect(h.clock.activeTimers, 2, reason: 'one idle timer per runtime');
      await h.scheduler.dispose();
      expect(h.clock.activeTimers, 0);
    });

    test('removing a plugin cancels its timer', () async {
      final h = _Harness();
      await h.install('p.a');
      await h.call('p.a');
      await pumpEventQueue();
      await h.scheduler.remove('p.a');
      expect(h.clock.activeTimers, 0);
    });
  });

  group('cap of loaded runtimes', () {
    test('the 7th plugin to load evicts the least recently used idle '
        'runtime', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g']);
      await h.touchInOrder(_ids);
      expect(h.loaded, _ids.toSet());
      // p.a was used first: it is the least recently used.
      expect(await h.call('p.g'), 1);
      await pumpEventQueue();
      expect(h.state('p.a'), PluginRuntimeState.unloaded);
      expect(h.loaded, {..._ids.skip(1), 'p.g'});
      // Reload of p.a evicts p.b now, and p.a has no globals left.
      expect(await h.call('p.a'), 1);
      await pumpEventQueue();
      expect(h.state('p.b'), PluginRuntimeState.unloaded);
      expect(h.loaded.length, 6);
    });

    test('use order, not load order, decides who is evicted', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g']);
      await h.touchInOrder(_ids);
      expect(await h.call('p.a'), 2);
      await pumpEventQueue();
      expect(await h.call('p.g'), 1);
      await pumpEventQueue();
      expect(h.state('p.b'), PluginRuntimeState.unloaded);
      expect(h.state('p.a'), PluginRuntimeState.ready);
    });

    test('busy runtimes are never evicted; the new call waits in its own '
        'queue and takes the slot that frees first', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g']);
      final (busy, requests) = await h.holdAll(_ids);
      expect(h.loaded.length, 6);

      final seventh = h.call('p.g');
      await pumpEventQueue();
      expect(await _isDone(seventh), isFalse);
      expect(h.scheduler.queuedCalls('p.g'), 1);
      expect(h.state('p.g'), PluginRuntimeState.unloaded);
      expect(h.loaded.length, 6, reason: 'no temporary excess');

      h.dispatcher.answer(requests[2], 'c');
      expect(await seventh, 1);
      expect(await busy[2], 'c');
      await pumpEventQueue();
      expect(h.state('p.c'), PluginRuntimeState.unloaded);
      expect(h.loaded.length, 6);
      for (final r in requests) {
        h.dispatcher.answer(r, 'x');
      }
      await Future.wait(busy);
    });

    test('a call waiting for a slot fails with queue-wait after the usual '
        'bound and does not take a slot later', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g']);
      final (busy, requests) = await h.holdAll(_ids, longDeadline: true);
      final seventh = h.call('p.g');
      await pumpEventQueue();
      h.clock.advance(pluginQueueWaitLimit);
      expect(
        await seventh,
        isA<PluginRateLimited>().having(
          (e) => e.reason,
          'reason',
          RateLimitReason.queueWait,
        ),
      );
      expect(h.scheduler.queuedCalls('p.g'), 0);
      h.dispatcher.answer(requests[0], 'a');
      await busy[0];
      await pumpEventQueue();
      expect(h.state('p.a'), PluginRuntimeState.ready);
      expect(h.state('p.g'), PluginRuntimeState.unloaded);
      for (final r in requests) {
        h.dispatcher.answer(r, 'x');
      }
      await Future.wait(busy);
    });

    test('waiting plugins get the freed slots in FIFO order', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g', 'p.h', 'p.i']);
      final (busy, requests) = await h.holdAll(_ids);
      // g, h and i keep their slot once they have it (they wait on the
      // host), so each needs a slot of its own.
      final g = h.call('p.g', 'wait');
      await pumpEventQueue();
      final hh = h.call('p.h', 'wait');
      await pumpEventQueue();
      final i = h.call('p.i', 'wait');
      await pumpEventQueue();
      expect(h.loaded, _ids.toSet());

      // Whichever plugin frees a slot, the first waiter gets it.
      h.dispatcher.answer(requests[4], 'e');
      final gReq = await h.dispatcher.waitFor('p.g');
      expect(h.dispatcher.of('p.h'), isEmpty);
      expect(h.dispatcher.of('p.i'), isEmpty);
      expect(h.state('p.g'), PluginRuntimeState.busy);

      h.dispatcher.answer(requests[1], 'b');
      final hReq = await h.dispatcher.waitFor('p.h');
      expect(h.dispatcher.of('p.i'), isEmpty);

      h.dispatcher.answer(requests[3], 'd');
      final iReq = await h.dispatcher.waitFor('p.i');
      expect(h.loaded.length, 6);

      for (final r in [gReq, hReq, iReq, ...requests]) {
        h.dispatcher.answer(r, 'x');
      }
      await Future.wait([g, hh, i, ...busy]);
    });

    test('suspended runtimes hold no worker and do not count', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g']);
      await h.touchInOrder(_ids);
      await h.scheduler.suspend('p.c', SuspensionReason.repeatedFaults);
      expect(h.state('p.c'), PluginRuntimeState.suspended);
      expect(h.loaded, _ids.toSet()..remove('p.c'));
      // A 6th loaded runtime fits without evicting anyone.
      expect(await h.call('p.g'), 1);
      await pumpEventQueue();
      expect(h.loaded, {..._ids.where((id) => id != 'p.c'), 'p.g'});
      // They are not idle-unloaded either.
      h.clock.advance(_five - const Duration(seconds: 10));
      expect(h.state('p.c'), PluginRuntimeState.suspended);
    });

    test('a call cancelled while waiting for a slot lets the next waiter '
        'through', () async {
      final h = _Harness();
      await h.installAll([..._ids, 'p.g', 'p.h']);
      final (busy, requests) = await h.holdAll(_ids);
      final cancel = CallCancellation();
      final g = _settle(
        h.scheduler.call(
          'p.g',
          'search',
          args: ['count', null],
          cancellation: cancel,
        ),
      );
      await pumpEventQueue();
      final hh = h.call('p.h');
      await pumpEventQueue();
      cancel.cancel();
      expect(await g, isA<PluginCallCancelled>());
      h.dispatcher.answer(requests[0], 'a');
      expect(await hh, 1, reason: 'the head of the waiters moved on');
      for (final r in requests) {
        h.dispatcher.answer(r, 'x');
      }
      await Future.wait(busy);
    });
  });
}
