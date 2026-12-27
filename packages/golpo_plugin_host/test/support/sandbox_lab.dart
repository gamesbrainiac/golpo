/// The world of the `plugin-sandbox` scenarios (task PLG-216): hostile
/// fixture plugins (`test/fixtures/hostile/`) registered with a real
/// [PluginScheduler] over real QuickJS runtimes in worker isolates, the
/// real [PluginLogStore] on an in-memory database and the real secure
/// storage service.
///
/// Time is simulated: the scheduler, every runtime and every deadline run on
/// one [FakeClock] that moves only when a step advances it. Limits that a
/// real CPU or heap would take seconds to reach are the reduced ones the
/// unit tests use (`resource_abuse_test.dart`); the spec's own values are
/// asserted from `policy.dart`, never typed here.
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../runtime/watchdog_test.dart' show FakeClock;
import 'https_harness.dart';
import 'shim.dart' show hostileFixture;

/// A runaway call reaches its CPU budget in milliseconds and a 256 KB stack
/// overflows quickly.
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

/// A budget below the real wait of the slow-fetch scenario (see
/// [SandboxLab.simulateSlowFetch]).
const _smallBudget = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 100),
);

/// The real time the "slow" fetch of a scenario takes: longer than
/// [_smallBudget], so that a wait charged to the CPU budget would fault.
const slowFetchRealWait = Duration(milliseconds: 250);

/// The limits a fixture runs under: the reduced ones where its abuse needs a
/// limit to be reached, the production defaults otherwise.
SandboxLimits _limitsOf(String fixture) => switch (fixture) {
  'allocation-bomb' => _tinyHeap,
  'infinite-loop' || 'top-level-loop' || 'deep-recursion' => _fast,
  _ => defaultSandboxLimits,
};

/// The domain every fixture's `host.fetch` URL belongs to.
const fixtureNetworkDomain = 'allowed.example';

/// One plugin of a scenario.
final class PluginSpec {
  PluginSpec(this.name, this.id, this.fixture) : limits = _limitsOf(fixture);

  /// The word a step calls it: `plugin`, `other`, or the quoted name.
  final String name;
  final String id;
  final String fixture;
  final capabilities = <PluginCapability>{PluginCapability.search};
  bool secureStorage = false;
  SandboxLimits limits;
  bool registered = false;
}

/// What a plugin's observer saw.
final class LabObserver extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];
  final started = <(int, String)>[];

  @override
  void callStarted(int callId, String entryPoint) =>
      started.add((callId, entryPoint));

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
}

/// A call in flight: its outcome (a value, or the error it ended with).
final class LabCall {
  LabCall(this.plugin, this.entryPoint, this.token);

  final PluginSpec plugin;
  final String entryPoint;
  final CallCancellation token;
  Object? outcome;
  bool done = false;
  late final Future<Object?> result;
}

/// How `host.fetch` is answered.
enum FetchMode {
  /// Never, until a step answers (the host fetch "never responds").
  held,

  /// By the app's own service from a hermetic server, with
  /// [LabDispatcher.servedBody] (the default).
  served,

  /// After [slowFetchRealWait] of real time, with the fake clock moved on by
  /// [LabDispatcher.simulatedWait].
  slow,
}

/// The host side of every plugin: `host.fetch` per [FetchMode], secure storage
/// through the real service; nothing else is granted to these fixtures.
final class LabDispatcher implements HostDispatcher {
  LabDispatcher(this._lab);

  final SandboxLab _lab;
  final requests = <HostRequest>[];
  final _held = <HostRequest, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  /// How each plugin's fetches are answered, by plugin id.
  final modes = <String, FetchMode>{};
  String servedBody = '';
  Duration simulatedWait = Duration.zero;

  Iterable<HostRequest> get fetches =>
      requests.where((r) => r.member == 'fetch');

  List<HostRequest> of(String pluginId) => [
    for (final r in requests)
      if (r.pluginId == pluginId) r,
  ];

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    _arrived.add(request);
    if (request.member.startsWith('secureStorage.')) {
      return _lab.secure.dispatch(request);
    }
    if (request.member != 'fetch') {
      return Future.error(StateError('unexpected ${request.member}'));
    }
    switch (modes[request.pluginId] ?? FetchMode.served) {
      case FetchMode.served:
        return _fetch(request);
      case FetchMode.held:
        final held = Completer<Object?>();
        _held[request] = held;
        return held.future;
      case FetchMode.slow:
        final held = Completer<Object?>();
        _held[request] = held;
        unawaited(
          Future<void>.delayed(slowFetchRealWait).then((_) {
            _lab.clock.advance(simulatedWait);
            if (!held.isCompleted) held.complete(_answer(request));
          }),
        );
        return held.future;
    }
  }

  /// The app's own `host.fetch`, against a hermetic server that answers every
  /// address with [servedBody]; it writes the plugin's log as in the app.
  Future<Object?> _fetch(HostRequest request) async {
    final server = await (_server ??= HttpsHarness.start());
    if (request.args.first case final String url) server.ok(url, servedBody);
    return (_services[request.pluginId] ??= PluginFetchService(
      pluginId: request.pluginId,
      client: server.client(const [fixtureNetworkDomain]),
      appVersion: '1.0.0',
      secrets: _lab.secrets,
      requests: PluginRequestLog(_lab.logs),
    )).handle(request);
  }

  Future<HttpsHarness>? _server;
  final _services = <String, PluginFetchService>{};

  Future<void> close() async => (await _server)?.close();

  /// What `host.fetch` resolves with when no server is involved.
  Map<String, Object?> _answer(HostRequest request) => {
    'status': 200,
    'headers': const <String, String>{},
    'url': request.args.first,
    'body': servedBody,
  };

  /// Answers a held [request] (a late answer, after its call ended).
  void answerLate(HostRequest request) {
    final held = _held[request];
    if (held != null && !held.isCompleted) {
      held.complete({
        'status': 200,
        'headers': const <String, String>{},
        'url': request.args.first,
        'body': 'late',
      });
    }
  }

  /// Completes when [pluginId] has made [count] requests in all.
  Future<void> waitFor(String pluginId, [int count = 1]) async {
    if (of(pluginId).length < count) {
      await _arrived.stream
          .firstWhere((_) => of(pluginId).length >= count)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw StateError('$pluginId made no request'),
          );
    }
  }
}

final class SandboxLab {
  SandboxLab._(this.db, this.dir) {
    dispatcher = LabDispatcher(this);
    scheduler = PluginScheduler(
      clock: clock,
      secrets: secrets,
      observerFor: (id) => observers.putIfAbsent(id, LabObserver.new),
      runtimeFactory: (bundle, observer) {
        final spec = specs.values.firstWhere((s) => s.id == bundle.pluginId);
        final rt = PluginRuntime(
          bundle,
          limits: spec.limits,
          hostDispatcher: dispatcher,
          logSink: logs,
          observer: observer,
          clock: clock,
          secrets: secrets,
          signInFlavour: SignInFlavour.open,
        );
        runtimes[bundle.pluginId] = rt;
        return rt;
      },
      signInFlavour: SignInFlavour.open,
    );
  }

  /// A lab with an empty plugin library; everything is closed at the end of
  /// the scenario.
  static Future<SandboxLab> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final dir = Directory.systemTemp.createTempSync('golpo-sandbox-');
    final lab = SandboxLab._(db, dir);
    addTearDown(() async {
      await lab.scheduler.dispose();
      await lab.dispatcher.close();
      await lab.logs.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });
    return lab;
  }

  final LibraryDatabase db;
  final Directory dir;
  final clock = FakeClock();
  final secrets = InMemorySecretRegistry();
  final secureStore = InMemorySecureKeyValueStore();
  final specs = <String, PluginSpec>{};
  final observers = <String, LabObserver>{};
  final runtimes = <String, PluginRuntime>{};
  late final PluginLogStore logs = PluginLogStore(db, secrets: secrets);
  late final PluginSecureStorageService secure = PluginSecureStorageService(
    store: secureStore,
    secrets: secrets,
  );
  late final LabDispatcher dispatcher;
  late final PluginScheduler scheduler;
  var _files = 0;

  /// The plugin a step calls [name] (`plugin` is the scenario's own).
  PluginSpec spec(String name) {
    final spec = specs[name];
    if (spec == null) throw StateError('no plugin "$name" in this scenario');
    return spec;
  }

  PluginRuntime runtime(String name) => runtimes[spec(name).id]!;

  LabObserver observer(String name) => observers[spec(name).id]!;

  /// Adds a plugin that runs the hostile fixture [fixture].
  PluginSpec add(String name, String fixture) {
    if (specs.containsKey(name)) throw StateError('"$name" is already added');
    final spec = specs[name] = PluginSpec(name, 'test.sandbox.$name', fixture);
    // These fixtures wait on a fetch the host does not answer.
    if (fixture == 'slow-call' || fixture == 'pending-fetch') {
      dispatcher.modes[spec.id] = FetchMode.held;
    }
    return spec;
  }

  /// Registers every plugin added so far with the scheduler.
  Future<void> ensure() async {
    for (final spec in specs.values) {
      if (spec.registered) continue;
      spec.registered = true;
      final file = File('${dir.path}/bundle-${_files++}.js')
        ..writeAsStringSync(_bundleOf(spec.fixture));
      await scheduler.register(
        PluginBundle(
          pluginId: spec.id,
          capabilities: spec.capabilities,
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          networkDomains: const [fixtureNetworkDomain],
          secureStorage: spec.secureStorage,
        ),
      );
    }
  }

  /// Starts a call of [entryPoint] on plugin [name] through the scheduler
  /// (which loads the runtime when needed) and returns at once.
  LabCall start(
    String name,
    String entryPoint, [
    List<Object?> args = const [],
  ]) {
    final spec = this.spec(name);
    final call = LabCall(spec, entryPoint, CallCancellation());
    call.result = scheduler
        .call(spec.id, entryPoint, args: args, cancellation: call.token)
        .then<Object?>((v) => v, onError: (Object e) => e)
        .then((outcome) {
          call.outcome = outcome;
          call.done = true;
          return outcome;
        });
    return call;
  }

  /// Registers the plugins, starts a call and waits for its outcome.
  Future<Object?> run(
    String name,
    String entryPoint, [
    List<Object?> args = const [],
  ]) async {
    await ensure();
    return start(name, entryPoint, args).result;
  }

  /// A fetch that takes [seconds] seconds to answer: the fake clock moves by
  /// that much while the real wait is [slowFetchRealWait] against a CPU budget
  /// below it, so a wait charged to the CPU budget would fault the call.
  void simulateSlowFetch(String name, int seconds) {
    final spec = this.spec(name)..limits = _smallBudget;
    dispatcher
      ..modes[spec.id] = FetchMode.slow
      ..simulatedWait = Duration(seconds: seconds);
  }

  /// Runs [body] and returns how far the process's resident set grew.
  Future<int> rssGrowthDuring(Future<void> Function() body) async {
    final before = ProcessInfo.currentRss;
    await body();
    return ProcessInfo.currentRss - before;
  }
}

/// The bundle of a hostile fixture. The `search` capability requires both
/// `search` and `getDetails` (plugin-host-api spec, "Entry points are gated
/// by capability"); a fixture that shows its abuse in only one of them gets
/// a do-nothing other one, so that it loads and its abuse is what the
/// scenario sees. The fixture of the missing entry point is left as it is.
String _bundleOf(String fixture) {
  final source = hostileFixture('$fixture.js');
  if (fixture == 'missing-entry-point') return source;
  final stubs = [
    for (final name in const ['search', 'getDetails'])
      if (!RegExp('function $name\\b').hasMatch(source))
        'function $name() { return null; }',
  ];
  return [source, ...stubs].join('\n');
}

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}
