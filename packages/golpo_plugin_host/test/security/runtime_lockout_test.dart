// Six plugins that hang must not lock out a seventh (task 4.7 of
// add-search-and-downloads; design D17): at most six runtimes are loaded, and
// a call that waits for a place gets one within 5 seconds.
//
// Real plugin code in real QuickJS workers, called through the real gateway.
// Two tests measure the wait on the real clock; the others move a fake clock
// to an instant, stop it there, and wait for what the workers do.
//
// Run this file alone, never two `dart test` processes in this package.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// What the task promises an honest plugin.
const _promise = Duration(seconds: 5);

const _all = {
  PluginCapability.search,
  PluginCapability.account,
  PluginCapability.source,
};

const _six = ['h.1', 'h.2', 'h.3', 'h.4', 'h.5', 'h.6'];
const _honest = 'test.honest';

/// Answers at once in every entry point.
const _answers = '''
function search(q) { return { items: [{ id: 'ok', title: 'Good book',
  authors: ['A'], availability: 'owned' }] }; }
function getDetails(id) { return { id: id, title: 'Good book', authors: ['A'],
  availability: { credits: 1 }, acquireMethods: ['credit'] }; }
function getDownload(id) { return { files: [{ url: 'https://example.org/a.mp3',
  sizeBytes: 100, mimeType: 'audio/mpeg' }] }; }
function getAccount() { return { signedIn: true, creditBalance: 3 }; }
function signIn() { return null; }
function signOut() { return null; }
function acquire(id) { return { status: 'owned' }; }
''';

/// Waits for a host call that is never answered, in [entries] (all without).
String _hangsIn([List<String>? entries]) {
  final names =
      entries ??
      const [
        'search',
        'getDetails',
        'getDownload',
        'getAccount',
        'signIn',
        'signOut',
        'acquire',
      ];
  return [
    _answers,
    for (final n in names)
      "$n = function () { return host.fetch('https://example.org/$n'); };",
  ].join('\n');
}

/// Runs without a pause in every search.
const _spins = '$_answers\nsearch = function () { for (;;) {} };';

/// Opens the sign-in sheet from inside a search, then hangs.
const _opensSheet =
    '$_answers\nsearch = async function () '
    "{ await host.auth.openSignIn({ url: 'https://example.org/login' }); "
    "return host.fetch('https://example.org/session'); };";

/// What a plugin was seen doing.
final class _Seen extends PluginCallObserver {
  final started = <String>[];
  final waiting = <String>[];
  final faults = <PluginFaultReason>[];

  @override
  void callStarted(int callId, String entryPoint) => started.add(entryPoint);

  @override
  void hostWaitStarted(int callId, int requestId, String member) =>
      waiting.add(member);

  @override
  void faulted(PluginFaultEvent event) => faults.add(event.reason);
}

/// Answers a host call only when a test says so. A sign-in sheet waits for
/// the user, as the real service does.
final class _Held implements HostDispatcher {
  final requests = <(String, Completer<Object?>)>[];

  @override
  Future<Object?> dispatch(HostRequest request) {
    final answer = Completer<Object?>();
    requests.add((request.pluginId, answer));
    return request.member == 'auth.openSignIn'
        ? request.whileUserWaits(() => answer.future)
        : answer.future;
  }

  void refuse(String pluginId) {
    for (final (id, answer) in requests) {
      if (id == pluginId && !answer.isCompleted) {
        answer.completeError(const HostCallError('network', 'gone'));
      }
    }
  }
}

final class _Logs implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

/// Moves only when a test says so.
final class _Clock implements WatchdogClock {
  final _clock = FakeClock(DateTime.utc(2026));

  @override
  Duration get now => _clock.now().difference(DateTime.utc(2026));

  @override
  Timer timer(Duration duration, void Function() callback) =>
      _clock.schedule(duration, callback);

  void advance(Duration by) => _clock.advance(by);
}

/// Waits for what a worker isolate does, never for a fixed time.
Future<void> _until(bool Function() done, String what) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 10)) fail('never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

final class _Lab {
  _Lab({
    WatchdogClock? clock,
    this.cpu = const Duration(milliseconds: 200),
    bool withLedger = false,
  }) : clock = clock ?? _Clock() {
    if (withLedger) ledger = CreditLedger(suspender: scheduler.suspend);
    addTearDown(() async {
      await scheduler.dispose();
      dir.deleteSync(recursive: true);
    });
  }

  final dir = Directory.systemTemp.createTempSync('golpo-lockout-');
  final WatchdogClock clock;
  final Duration cpu;
  CreditLedger? ledger;
  final host = _Held();
  final logs = _Logs();
  final table = GatewayPluginTable();
  final seen = <String, _Seen>{};
  final _issuer = SpendConfirmationIssuer();
  late final scheduler = PluginScheduler(
    clock: clock,
    signInFlavour: SignInFlavour.open,
    observerFor: (id) => seen[id] = _Seen(),
    runtimeFactory: (bundle, observer) => PluginRuntime(
      bundle,
      limits: SandboxLimits(
        memoryBytes: 32 << 20,
        stackBytes: 256 << 10,
        cpuBudget: cpu,
      ),
      hostDispatcher: host,
      observer: observer,
      clock: clock,
      signInFlavour: SignInFlavour.open,
    ),
  );
  late final gateway = PluginGateway(
    scheduler: scheduler,
    plugins: table,
    logSink: logs,
    creditLedger: ledger,
  );
  var _n = 0;

  void advance(Duration by) => (clock as _Clock).advance(by);

  Future<void> install(String id, String source) async {
    final file = File('${dir.path}/${_n++}.js')..writeAsStringSync(source);
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: _all,
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        networkDomains: const ['example.org'],
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: _all,
        allowlist: DomainAllowlist.parse(const ['example.org']),
        enabled: true,
      ),
    );
  }

  /// Six plugins of [source] and the honest one.
  Future<void> installSix(String source) async {
    for (final id in _six) {
      await install(id, source);
    }
    await install(_honest, _answers);
  }

  /// The user confirmed one credit for the book of [id] on the sheet.
  Future<SpendConfirmation> confirm(String id) async {
    final details = (await gateway.getDetails(id, 'ok')).valueOrNull!;
    return _issuer.issueAfterUserConfirmed(
      SpendOffer.fromDetails(
        id,
        details,
        pluginGeneration: scheduler.generationOf(id).number,
      )!,
    );
  }

  Future<GatewayResult<Object?>> search(String id) =>
      gateway.search(id, const PluginSearchQuery(text: 'dracula'));

  /// Until each of [ids] runs [entry].
  Future<void> running(Iterable<String> ids, String entry) => _until(
    () => ids.every((id) => seen[id]!.started.contains(entry)),
    'every plugin runs $entry',
  );

  /// Until each of [ids] waits for the host, so that [_Held.refuse] ends it.
  Future<void> hanging(Iterable<String> ids) => _until(
    () => ids.every((id) => host.requests.any((r) => r.$1 == id)),
    'every plugin waits for the host',
  );

  Set<String> get loaded => {
    for (final s in scheduler.loadedRuntimes) s.pluginId,
  };
}

final _putOut = isA<GatewayFailure<Object?>>()
    .having((f) => f.error.code, 'code', GatewayErrorCode.rateLimited)
    .having((f) => f.error.reason, 'reason', 'slot-needed')
    .having((f) => f.error.retryAfterSeconds, 'retryAfterSeconds', 1);

/// The outcome of [f] so far.
List<Object?> _outcome(Future<Object?> f) {
  final out = <Object?>[];
  unawaited(f.then(out.add));
  return out;
}

void main() {
  group('six hanging plugins beside an honest one, on the real clock (T5)', () {
    for (final entry in ['search', 'getDownload']) {
      test('the honest $entry starts within 5 s', () async {
        final lab = _Lab(clock: SystemWatchdogClock());
        await lab.installSix(_hangsIn());
        Future<GatewayResult<Object?>> call(String id) => entry == 'search'
            ? lab.search(id)
            : lab.gateway.getDownload(id, 'ok');
        for (final id in _six) {
          unawaited(call(id));
        }
        await lab.running(_six, entry);

        final watch = Stopwatch()..start();
        final honest = _outcome(call(_honest));
        var most = 0;
        await _until(() {
          if (lab.loaded.length > most) most = lab.loaded.length;
          return lab.seen[_honest]!.started.isNotEmpty;
        }, 'the honest $entry starts');
        final waited = watch.elapsed;
        printOnFailure('waited $waited');
        expect(waited, lessThan(_promise));
        await _until(() => honest.isNotEmpty, 'the honest answer');
        expect(honest.single, isA<GatewaySuccess<Object?>>());
        expect(most, pluginMaxLoadedRuntimes, reason: 'the cap holds');
      });
    }
  });

  test('plugins that run without a pause are put out too', () async {
    final lab = _Lab(cpu: const Duration(seconds: 120));
    await lab.installSix(_spins);
    final hung = [for (final id in _six) _outcome(lab.search(id))];
    await lab.running(_six, 'search');
    final honest = lab.search(_honest);
    await pumpEventQueue();
    lab.advance(_promise);
    expect(await honest, isA<GatewaySuccess<Object?>>());
    expect(hung.where((o) => o.isNotEmpty), hasLength(1));
  });

  test('plugins that hang with a full queue give their place up', () async {
    final lab = _Lab();
    await lab.installSix(_hangsIn());
    for (final id in _six) {
      for (var i = 0; i <= pluginMaxQueuedCalls; i++) {
        unawaited(lab.search(id));
      }
    }
    await lab.running(_six, 'search');
    final honest = lab.search(_honest);
    await pumpEventQueue();
    lab.advance(_promise);
    expect(await honest, isA<GatewaySuccess<Object?>>());
    expect(lab.loaded.length, lessThanOrEqualTo(pluginMaxLoadedRuntimes));
  });

  test('a queue of short calls gives its place up between two of them, and '
      'loses none', () async {
    final lab = _Lab();
    await lab.installSix(_hangsIn());
    final short = _outcome(lab.search('h.1'));
    final next = _outcome(lab.gateway.getDetails('h.1', 'ok'));
    for (final id in _six.skip(1)) {
      unawaited(lab.search(id));
    }
    await lab.running(_six, 'search');
    await lab.hanging(_six);
    final honest = lab.search(_honest);
    await pumpEventQueue();
    // The first call of h.1 ends by itself; its second has not begun.
    lab.host.refuse('h.1');
    expect(await honest, isA<GatewaySuccess<Object?>>());
    expect(short, hasLength(1));
    expect(next, isEmpty);
    // It comes back in its turn, on the place the honest plugin left.
    await lab.running(['h.1'], 'getDetails');
    expect(lab.seen[_honest]!.started, ['search']);
  });

  test('the call put out is told to try again, its log says why, and it is '
      'neither a fault nor a back-off', () async {
    final lab = _Lab();
    await lab.installSix(_hangsIn());
    final hung = <String, List<Object?>>{};
    for (final id in _six) {
      hung[id] = _outcome(lab.search(id));
      await lab.running([id], 'search');
      lab.advance(const Duration(milliseconds: 100));
    }
    final honest = lab.search(_honest);
    await pumpEventQueue();
    lab.advance(_promise);
    await honest;

    // Only the one that ran longest.
    expect(hung.remove('h.1')!.single, _putOut);
    expect(hung.values, everyElement(isEmpty));
    expect(lab.seen['h.1']!.faults, isEmpty);
    expect(lab.scheduler.suspensionOf('h.1'), isNull);
    final entry = lab.logs.entries.singleWhere((e) => e.fromHost);
    expect(entry.pluginId, 'h.1');
    expect(entry.entryPoint, 'search');
    expect(entry.level, PluginLogLevel.warn);
    expect(
      entry.message,
      'search was stopped to make room: 6 plugins were running and another '
      'one had waited 3s. This does not count as an error of the plugin.',
    );
    expect(entry.message, isNot(contains(_honest)));

    // The next call reaches the plugin.
    unawaited(lab.search('h.1'));
    await _until(
      () => lab.seen['h.1']!.started.length == 2,
      'the plugin is called again',
    );
  });

  group('what is never put out', () {
    /// Six that keep their place, then the honest call: nothing moves until
    /// one of the six ends by itself.
    Future<void> keeps(
      _Lab lab,
      String entry,
      Future<Object?> Function(String id) call,
    ) async {
      final kept = [for (final id in _six) _outcome(call(id))];
      await lab.running(_six, entry);
      await lab.hanging(_six);
      final honest = lab.search(_honest);
      await pumpEventQueue();
      lab.advance(const Duration(seconds: 20));
      await pumpEventQueue();
      expect(kept, everyElement(isEmpty));
      expect(lab.seen[_honest]!.started, isEmpty);
      lab.host.refuse('h.4');
      expect(await honest, isA<GatewaySuccess<Object?>>());
      expect(kept.where((o) => o.isNotEmpty), hasLength(1));
    }

    /// Six confirmed spends that hang in [entry].
    Future<void> keepsSpends(_Lab lab, String entry) async {
      await lab.installSix(_hangsIn([entry]));
      final confirmed = {for (final id in _six) id: await lab.confirm(id)};
      await keeps(
        lab,
        entry,
        (id) => lab.gateway.acquire(id, 'ok', 'credit', confirmed[id]!),
      );
    }

    test('a spend', () => keepsSpends(_Lab(), 'acquire'));

    test('the balance read that belongs to a spend', () async {
      await keepsSpends(_Lab(withLedger: true), 'getAccount');
    });

    test('a sign-in and a sign-out', () async {
      final lab = _Lab();
      await lab.installSix(_hangsIn());
      await keeps(lab, 'signIn', lab.gateway.signIn);
      final out = _Lab();
      await out.installSix(_hangsIn());
      await keeps(out, 'signOut', out.gateway.signOut);
    });

    for (final answered in [false, true]) {
      test('a call whose sign-in sheet is ${answered ? 'answered' : 'open'}: '
          'a younger call goes instead', () async {
        final lab = _Lab();
        await lab.install('h.1', _opensSheet);
        for (final id in _six.skip(1)) {
          await lab.install(id, _hangsIn());
        }
        await lab.install(_honest, _answers);
        final sheet = _outcome(lab.search('h.1'));
        final waiting = lab.seen['h.1']!.waiting;
        await _until(() => waiting.isNotEmpty, 'the sheet is open');
        if (answered) {
          lab.host.requests.single.$2.complete('signed in');
          await _until(() => waiting.length == 2, 'the plugin goes on');
        }
        lab.advance(const Duration(seconds: 1));
        final others = [
          for (final id in _six.skip(1)) _outcome(lab.search(id)),
        ];
        await lab.running(_six, 'search');
        final honest = lab.search(_honest);
        await pumpEventQueue();
        lab.advance(_promise);
        expect(await honest, isA<GatewaySuccess<Object?>>());
        expect(sheet, isEmpty);
        expect(others.where((o) => o.isNotEmpty), hasLength(1));
      });
    }

    test('a call with a spend behind it in the queue', () async {
      final lab = _Lab();
      await lab.installSix(_hangsIn(['search']));
      final confirmed = await lab.confirm('h.1');
      final oldest = _outcome(lab.search('h.1'));
      await lab.running(['h.1'], 'search');
      final spend = _outcome(
        lab.gateway.acquire('h.1', 'ok', 'credit', confirmed),
      );
      lab.advance(const Duration(seconds: 1));
      for (final id in _six.skip(1)) {
        unawaited(lab.search(id));
      }
      await lab.running(_six, 'search');
      await lab.hanging(_six);
      final honest = lab.search(_honest);
      await pumpEventQueue();
      lab.advance(_promise);
      expect(await honest, isA<GatewaySuccess<Object?>>());
      expect(oldest, isEmpty);
      expect(spend, isEmpty);
      // The spend then goes through on its first and only try.
      lab.host.refuse('h.1');
      await _until(() => spend.isNotEmpty, 'the spend ends');
      expect(spend.single, isA<GatewaySuccess<Object?>>());
      expect(lab.seen['h.1']!.started, ['getDetails', 'search', 'acquire']);
    });
  });

  group('honest plugins', () {
    test('an idle runtime goes before any running call', () async {
      final lab = _Lab();
      await lab.installSix(_hangsIn(['search']));
      await lab.gateway.getDetails('h.6', 'ok');
      final hung = [for (final id in _six.take(5)) _outcome(lab.search(id))];
      await lab.running(_six.take(5), 'search');
      lab.advance(_promise);
      expect(await lab.search(_honest), isA<GatewaySuccess<Object?>>());
      expect(hung, everyElement(isEmpty));
    });

    test('a waiting plugin puts nobody out who has run under 3 s, nor before '
        'it has waited 3 s itself', () async {
      final lab = _Lab();
      await lab.installSix(_hangsIn());
      final slow = [for (final id in _six) _outcome(lab.search(id))];
      await lab.running(_six, 'search');
      lab.advance(const Duration(seconds: 10));
      final honest = _outcome(lab.search(_honest));
      await pumpEventQueue();
      lab.advance(pluginPlacePatience - const Duration(milliseconds: 1));
      await pumpEventQueue();
      expect(slow, everyElement(isEmpty));
      expect(honest, isEmpty);
      lab.advance(const Duration(milliseconds: 1));
      await _until(() => honest.isNotEmpty, 'the honest answer');
      expect(slow.where((o) => o.isNotEmpty), hasLength(1));
    });

    test('six slow ones and a seventh: one is told to try again, the others '
        'finish', () async {
      final lab = _Lab();
      await lab.installSix(_hangsIn());
      final slow = [for (final id in _six) lab.search(id)];
      await lab.running(_six, 'search');
      await lab.hanging(_six);
      final seventh = lab.search(_honest);
      await pumpEventQueue();
      lab.advance(_promise);
      expect(await seventh, isA<GatewaySuccess<Object?>>());
      _six.forEach(lab.host.refuse);
      final ends = await Future.wait(slow);
      expect(ends.where((e) => _putOut.matches(e, {})), hasLength(1));
      for (final id in _six) {
        expect(lab.scheduler.suspensionOf(id), isNull);
      }
    });
  });
}
