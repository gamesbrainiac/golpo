// Pausing the watchdog while a host-owned sheet waits for the user (task
// 2.19 of add-plugin-runtime; design D7 "Time"; plugin-sandbox spec,
// "Wall-clock call duration limit"), against real QuickJS plugins.
//
// The "sheet" is a host service that calls `HostRequest.pauseForUser` for
// `host.fetch('sheet…')` and holds the request until the test answers it;
// any other request is held without pausing. Deadlines and the 15 minute
// cap run on a fake clock the test advances, so no test sleeps.
import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'watchdog_test.dart' show FakeClock;

const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 300),
);

const _thirty = Duration(seconds: 30);
const _cap = Duration(minutes: 15);

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// Holds every request; pauses the deadline for `fetch('sheet…')`.
final class SheetDispatcher implements HostDispatcher {
  final requests = <HostRequest>[];
  final waits = <int, UserWait>{};
  final _held = <int, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  /// Whether `fetch('sheet…')` pauses (false: an ordinary service).
  bool pauses = true;

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final arg = request.args.isEmpty ? null : request.args.first;
    if (pauses && arg is String && arg.startsWith('sheet')) {
      waits[request.requestId] = request.pauseForUser();
    }
    final c = Completer<Object?>();
    _held[request.requestId] = c;
    _arrived.add(request);
    return c.future;
  }

  HostRequest named(String arg) =>
      requests.lastWhere((r) => r.args.first == arg);

  void answer(String arg, Object? value) =>
      _held[named(arg).requestId]!.complete(value);

  void fail(String arg, Object error) =>
      _held[named(arg).requestId]!.completeError(error);

  Future<void> waitFor(int count) async {
    if (requests.length >= count) return;
    await _arrived.stream.firstWhere((_) => requests.length >= count);
  }
}

final class PauseObserver extends PluginCallObserver {
  final events = <String>[];
  final faults = <PluginFaultEvent>[];
  final _seen = StreamController<String>.broadcast();

  void _add(String e) {
    events.add(e);
    _seen.add(e);
  }

  @override
  void userWaitStarted(int callId, int requestId, Duration left) =>
      _add('pause $requestId left ${left.inSeconds}s');

  @override
  void userWaitEnded(
    int callId,
    int requestId,
    Duration waited,
    Duration callTotal,
  ) => _add(
    'resume $requestId waited ${waited.inSeconds}s '
    'total ${callTotal.inSeconds}s',
  );

  @override
  void userWaitCapReached(int callId, Duration callTotal) =>
      _add('cap total ${callTotal.inSeconds}s');

  @override
  void callEnded(int callId) => _add('end');

  @override
  void faulted(PluginFaultEvent event) {
    faults.add(event);
    _add('fault ${event.reason.wireName}');
  }

  Future<void> waitFor(String event) async {
    if (events.contains(event)) return;
    await _seen.stream.firstWhere((e) => e == event);
  }
}

/// `search(mode, n)` runs the branch named by mode.
const _modes = '''
function spin() { while (true) {} }
async function search(mode, n) {
  switch (mode) {
    case 'sheet': return await host.fetch('sheet');
    case 'plainThenSheet': { await host.fetch('plain'); return await host.fetch('sheet'); }
    case 'sheetThenPlain': { await host.fetch('sheet'); return await host.fetch('plain'); }
    case 'alternate': {
      for (var i = 0; i < n; i++) { await host.fetch('plain' + i); await host.fetch('sheet' + i); }
      return 'done';
    }
    case 'sheets': {
      var got = [];
      for (var i = 0; i < n; i++) { try { got.push(await host.fetch('sheet' + i)); } catch (e) { got.push('x'); } }
      return got;
    }
    case 'twoSheets': return await Promise.all([host.fetch('sheetA'), host.fetch('sheetB')]);
    case 'sheetAndPlain': return await Promise.all([host.fetch('sheet'), host.fetch('plain')]);
    case 'sheetCatch': { try { await host.fetch('sheet'); } catch (e) {} return await host.fetch('plain'); }
    case 'sheetThenSpin': { const p = host.fetch('sheet'); await host.fetch('plain'); spin(); return await p; }
    case 'plain': return await host.fetch('plain');
  }
  return 'unknown ' + mode;
}
async function getDetails(id) { return null; }
''';

final class _Rig {
  _Rig({SandboxLimits limits = _fast}) {
    final file = File('${_dir.path}/bundle-${_n++}.js')
      ..writeAsStringSync(_modes);
    rt = PluginRuntime(
      PluginBundle(
        pluginId: 'test.pause.$_n',
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
      ),
      limits: limits,
      hostDispatcher: dispatcher,
      observer: observer,
      clock: clock,
      signInFlavour: SignInFlavour.open,
    );
    addTearDown(rt.dispose);
  }

  final clock = FakeClock();
  final dispatcher = SheetDispatcher();
  final observer = PauseObserver();
  late final PluginRuntime rt;
  late int callId;

  /// Starts `search(mode, n)`; the result is captured, never unhandled.
  Future<Object?> start(String mode, [int n = 0]) async {
    await rt.load();
    final result = rt.call('search', [mode, n]);
    callId = rt.activeCallId!;
    return _settle(result);
  }

  DeadlineStatus get deadline => rt.deadlineOf(callId)!;

  void advance(Duration by) => clock.advance(by);
}

/// [f]'s value, or its error as a value (so a failure is never unhandled
/// while a test advances the clock).
Future<Object?> _settle(Future<Object?> f) =>
    f.then<Object?>((v) => v, onError: (Object e) => e);

TypeMatcher<PluginFault> _fault(PluginFaultReason reason) =>
    isA<PluginFault>().having((f) => f.reason, 'reason', reason);

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-pause-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  test('the cap is 15 minutes (policy.dart)', () {
    expect(pluginUserWaitCap, _cap);
  });

  group('remaining time', () {
    test('is frozen while the sheet waits and continues from the same '
        'remaining time', () async {
      final r = _Rig();
      final result = r.start('plainThenSheet');
      await r.dispatcher.waitFor(1);
      r.advance(const Duration(seconds: 10));
      r.dispatcher.answer('plain', 'p');
      await r.dispatcher.waitFor(2);
      expect(r.deadline.isPaused, isTrue);
      expect(r.deadline.remaining, const Duration(seconds: 20));
      r.advance(const Duration(minutes: 10));
      expect(r.deadline.isPaused, isTrue);
      expect(r.deadline.remaining, const Duration(seconds: 20));
      r.dispatcher.answer('sheet', 'signed in');
      expect(await result, 'signed in');
      expect(r.observer.faults, isEmpty);
    });

    test('the timeout still fires once the remaining time has run after '
        'the sheet closed', () async {
      final r = _Rig();
      final result = r.start('sheetThenPlain');
      await r.dispatcher.waitFor(1);
      r.advance(const Duration(minutes: 5));
      r.dispatcher.answer('sheet', 's');
      await r.dispatcher.waitFor(2);
      expect(r.deadline.isPaused, isFalse);
      expect(r.deadline.remaining, _thirty);
      r.advance(const Duration(seconds: 29));
      expect(r.rt.activeCallId, r.callId);
      r.advance(const Duration(seconds: 1));
      expect(await result, _fault(PluginFaultReason.timeout));
      expect(r.observer.faults.single.reason, PluginFaultReason.timeout);
      expect(r.dispatcher.named('plain').cancellation.isCancelled, isTrue);
    });

    test('repeated sheets give no extra time: the deadline passes after '
        '30 s of unpaused time in all', () async {
      final r = _Rig();
      final result = r.start('alternate', 3);
      for (var i = 0; i < 2; i++) {
        await r.dispatcher.waitFor(2 * i + 1);
        r.advance(const Duration(seconds: 12));
        r.dispatcher.answer('plain$i', 'p');
        await r.dispatcher.waitFor(2 * i + 2);
        r.advance(const Duration(minutes: 3));
        expect(
          r.deadline.remaining,
          _thirty - const Duration(seconds: 12) * (i + 1),
        );
        r.dispatcher.answer('sheet$i', 's');
      }
      await r.dispatcher.waitFor(5);
      r.advance(const Duration(seconds: 5));
      expect(r.rt.activeCallId, r.callId);
      r.advance(const Duration(seconds: 1));
      expect(await result, _fault(PluginFaultReason.timeout));
    });

    test('another host request in flight keeps the deadline running during '
        'a sheet', () async {
      final r = _Rig();
      final result = r.start('sheetAndPlain');
      await r.dispatcher.waitFor(2);
      expect(r.deadline.isPaused, isFalse);
      r.advance(_thirty);
      expect(await result, _fault(PluginFaultReason.timeout));
      expect(r.dispatcher.named('sheet').cancellation.isCancelled, isTrue);
    });

    test('the deadline freezes again once only the sheet is left', () async {
      final r = _Rig();
      final result = r.start('sheetAndPlain');
      await r.dispatcher.waitFor(2);
      r.advance(const Duration(seconds: 8));
      r.dispatcher.answer('plain', 'p');
      await pumpEventQueue();
      expect(r.deadline.isPaused, isTrue);
      expect(r.deadline.remaining, const Duration(seconds: 22));
      r.advance(const Duration(minutes: 4));
      r.dispatcher.answer('sheet', 's');
      expect(await result, ['s', 'p']);
    });
  });

  group('the 15 minute cap', () {
    test(
      'closes the sheet and cancels the call, which is not a fault',
      () async {
        final r = _Rig();
        final result = r.start('sheet');
        await r.dispatcher.waitFor(1);
        final sheet = r.dispatcher.named('sheet');
        r.advance(_cap - const Duration(seconds: 1));
        expect(sheet.cancellation.isCancelled, isFalse);
        expect(r.deadline.remaining, _thirty);
        r.advance(const Duration(seconds: 1));
        expect(sheet.cancellation.isCancelled, isTrue);
        expect(await result, isA<PluginCallCancelled>());
        expect(r.observer.faults, isEmpty);
        expect(r.observer.events, contains('cap total 900s'));
        // The worker dropped the call without running plugin code: the
        // runtime stays and serves the next call.
        expect(r.rt.state, PluginRuntimeState.ready);
      },
    );

    test('counts every sheet of the call together, so chaining sheets '
        'cannot keep a call alive', () async {
      final r = _Rig();
      final result = r.start('sheets', 5);
      for (var i = 0; i < 2; i++) {
        await r.dispatcher.waitFor(i + 1);
        r.advance(const Duration(minutes: 6));
        r.dispatcher.fail(
          'sheet$i',
          const HostCallError('auth-required', 'closed', reason: 'cancelled'),
        );
      }
      await r.dispatcher.waitFor(3);
      r.advance(const Duration(minutes: 3) - const Duration(seconds: 1));
      expect(r.dispatcher.named('sheet2').cancellation.isCancelled, isFalse);
      r.advance(const Duration(seconds: 1));
      expect(r.dispatcher.named('sheet2').cancellation.isCancelled, isTrue);
      expect(await result, isA<PluginCallCancelled>());
      expect(r.observer.faults, isEmpty);
    });

    test('overlapping sheets count once toward the cap', () async {
      final r = _Rig();
      final result = r.start('twoSheets');
      await r.dispatcher.waitFor(2);
      r.advance(const Duration(minutes: 10));
      r.dispatcher.answer('sheetA', 'a');
      await pumpEventQueue();
      r.advance(const Duration(minutes: 4));
      r.dispatcher.answer('sheetB', 'b');
      expect(await result, ['a', 'b']);
      final a = r.dispatcher.named('sheetA').requestId;
      final b = r.dispatcher.named('sheetB').requestId;
      expect(r.observer.events, contains('resume $a waited 600s total 600s'));
      expect(r.observer.events, contains('resume $b waited 840s total 840s'));
    });
  });

  group('pauses never leak', () {
    test(
      'overlapping sheets: the deadline runs only when none is left',
      () async {
        final r = _Rig();
        final result = r.start('twoSheets');
        await r.dispatcher.waitFor(2);
        expect(r.deadline.isPaused, isTrue);
        r.advance(const Duration(minutes: 2));
        r.dispatcher.answer('sheetA', 'a');
        await pumpEventQueue();
        expect(r.deadline.isPaused, isTrue);
        r.advance(const Duration(minutes: 2));
        // Resuming a request whose wait already ended with it does nothing.
        r.dispatcher.waits[r.dispatcher.named('sheetA').requestId]!.resume();
        expect(r.deadline.isPaused, isTrue);
        r.dispatcher.answer('sheetB', 'b');
        expect(await result, ['a', 'b']);
      },
    );

    test('a resumed handle, resumed twice, ends one pause only', () async {
      final r = _Rig();
      final result = r.start('sheet');
      await r.dispatcher.waitFor(1);
      final sheet = r.dispatcher.named('sheet');
      final second = sheet.pauseForUser();
      final first = r.dispatcher.waits[sheet.requestId]!
        ..resume()
        ..resume();
      expect(r.deadline.isPaused, isTrue);
      second.resume();
      expect(r.deadline.isPaused, isFalse);
      first.resume();
      second.resume();
      expect(r.deadline.isPaused, isFalse);
      r.advance(_thirty);
      expect(await result, _fault(PluginFaultReason.timeout));
    });

    test('ends when the sheet\'s request fails', () async {
      final r = _Rig();
      final result = r.start('sheetCatch');
      await r.dispatcher.waitFor(1);
      r.advance(const Duration(minutes: 1));
      r.dispatcher.fail(
        'sheet',
        const HostCallError('auth-required', 'closed', reason: 'cancelled'),
      );
      await r.dispatcher.waitFor(2);
      expect(r.deadline.isPaused, isFalse);
      r.advance(_thirty);
      expect(await result, _fault(PluginFaultReason.timeout));
    });

    test('pausing after the request was answered pauses nothing', () async {
      final r = _Rig()..dispatcher.pauses = false;
      final result = r.start('sheetThenPlain');
      await r.dispatcher.waitFor(1);
      final sheet = r.dispatcher.named('sheet');
      r.dispatcher.answer('sheet', 's');
      await r.dispatcher.waitFor(2);
      sheet.pauseForUser();
      expect(r.deadline.isPaused, isFalse);
      r.advance(_thirty);
      expect(await result, _fault(PluginFaultReason.timeout));
    });

    test('cancelling the call ends the pause and fires the sheet\'s '
        'cancellation once', () async {
      final r = _Rig();
      final result = r.start('sheet');
      await r.dispatcher.waitFor(1);
      final sheet = r.dispatcher.named('sheet');
      var fired = 0;
      unawaited(sheet.cancellation.whenCancelled.then((_) => fired++));
      r.advance(const Duration(minutes: 3));
      expect(r.rt.cancel(r.callId), isTrue);
      expect(await result, isA<PluginCallCancelled>());
      expect(fired, 1);
      expect(sheet.pauseForUser, returnsNormally);
      expect(
        r.observer.events,
        contains('resume ${sheet.requestId} waited 180s total 180s'),
      );
      // No cap timer outlives the call.
      r.advance(_cap * 2);
      expect(r.observer.events.where((e) => e.startsWith('cap')), isEmpty);
      expect(r.observer.faults, isEmpty);
    });

    test('disposing of the runtime ends the pause', () async {
      final r = _Rig();
      final result = r.start('sheet');
      await r.dispatcher.waitFor(1);
      final sheet = r.dispatcher.named('sheet');
      await r.rt.dispose();
      expect(await result, isA<PluginRuntimeDisposed>());
      expect(sheet.cancellation.isCancelled, isTrue);
      expect(
        r.observer.events,
        contains('resume ${sheet.requestId} waited 0s total 0s'),
      );
      r.advance(_cap * 2);
      expect(r.clock.pending, 0);
      expect(r.observer.faults, isEmpty);
    });
  });

  group('plugin code during a pause', () {
    test('a plugin that spins while its sheet is open is still stopped by '
        'the CPU budget', () async {
      final r = _Rig();
      final result = r.start('sheetThenSpin');
      await r.dispatcher.waitFor(2);
      r.dispatcher.answer('plain', 'p');
      expect(await result, _fault(PluginFaultReason.cpuLimit));
      expect(r.dispatcher.named('sheet').cancellation.isCancelled, isTrue);
    });

    test('nothing plugin code can reach starts a pause: an ordinary service '
        'never pauses, so the deadline passes', () async {
      final r = _Rig()..dispatcher.pauses = false;
      final result = r.start('sheet');
      await r.dispatcher.waitFor(1);
      expect(r.deadline.isPaused, isFalse);
      r.advance(_thirty);
      expect(await result, _fault(PluginFaultReason.timeout));
      expect(r.observer.events.where((e) => e.startsWith('pause')), isEmpty);
    });
  });

  test('observer events report pauses with durations only', () async {
    final r = _Rig();
    final result = r.start('plainThenSheet');
    await r.dispatcher.waitFor(1);
    r.advance(const Duration(seconds: 4));
    r.dispatcher.answer('plain', 'p');
    await r.dispatcher.waitFor(2);
    r.advance(const Duration(minutes: 2));
    r.dispatcher.answer('sheet', 's');
    expect(await result, 's');
    final sheet = r.dispatcher.named('sheet').requestId;
    expect(r.observer.events, [
      'pause $sheet left 26s',
      'resume $sheet waited 120s total 120s',
      'end',
    ]);
  });

  group('the scheduler', () {
    test('reports the paused deadline; queued calls keep their queue-wait '
        'limit', () async {
      final clock = FakeClock();
      final dispatcher = SheetDispatcher();
      final observer = PauseObserver();
      final scheduler = PluginScheduler(
        clock: clock,
        observerFor: (_) => observer,
        runtimeFactory: (bundle, obs) => PluginRuntime(
          bundle,
          limits: _fast,
          hostDispatcher: dispatcher,
          observer: obs,
          clock: clock,
          signInFlavour: SignInFlavour.open,
        ),
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(scheduler.dispose);
      final file = File('${_dir.path}/bundle-${_n++}.js')
        ..writeAsStringSync(_modes);
      const id = 'test.pause.scheduler';
      await scheduler.register(
        PluginBundle(
          pluginId: id,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: _sha(file.readAsBytesSync()),
          networkDomains: const ['example.org'],
        ),
      );
      final signIn = _settle(scheduler.call(id, 'search', args: ['sheet', 0]));
      await dispatcher.waitFor(1);
      final callId = dispatcher.requests.single.callId;
      expect(scheduler.deadlineOf(id, callId)!.isPaused, isTrue);
      final queued = _settle(scheduler.call(id, 'search', args: ['plain', 0]));
      clock.advance(pluginQueueWaitLimit);
      expect(
        await queued,
        isA<PluginRateLimited>().having(
          (e) => e.reason,
          'reason',
          RateLimitReason.queueWait,
        ),
      );
      expect(scheduler.deadlineOf(id, callId)!.remaining, _thirty);
      dispatcher.answer('sheet', 'ok');
      expect(await signIn, 'ok');
      expect(observer.faults, isEmpty);
    });
  });
}
