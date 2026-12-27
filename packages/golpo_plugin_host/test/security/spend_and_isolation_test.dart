// The plugin host's half of the spending security regressions (task 4.4 of
// add-search-and-downloads; search-to-listen spec, "No spend path skips the
// confirmation"). The core's half, with the list of every path that can
// spend, is `packages/golpo_core/test/security/spending_security_test.dart`.
//
// Real plugin code in real QuickJS workers, called through the real gateway:
//
// - The paths around the download queue (a link refresh, a transfer the
//   background engine finished, a relaunch, an update of the plugin) call
//   `getDownload` and never `acquire`.
// - While the hostile bundles of `test/fixtures/hostile/` and plugins that
//   hang, throw, flood or answer with another plugin's ids in every entry
//   point are at work, an honest plugin's search, spend and download end as
//   if they were alone.
//
// Already pinned elsewhere: the host object has no member that starts a spend
// (`gateway/acquire_call_sites_test.dart`), a plugin that spends by itself or
// charges more than confirmed is suspended (`gateway/credit_ledger_test.dart`),
// and each abuse ends in its own fault (`resource_abuse_test.dart`).
//
// Run this file alone, never two `dart test` processes in this package.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../../../golpo_core/test/support/download_manager_rig.dart';
import '../support/shim.dart' show hostileFixture;
import 'contract_abuse/harness.dart' show abuseSource;

const _all = {
  PluginCapability.search,
  PluginCapability.account,
  PluginCapability.source,
};

/// Small, so a runaway call ends in milliseconds.
const _limits = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 200),
);

/// The file every honest `getDownload` answers with (see `abuseSource`).
final _descriptor = DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https('example.org', '/a.mp3'),
      sizeBytes: 100,
      mimeType: 'audio/mpeg',
    ),
  ],
);

/// A plugin that does [body] in every entry point.
String _everywhere(String body) => [
  for (final name in [
    'search',
    'getDetails',
    'getDownload',
    'getAccount',
    'signIn',
    'signOut',
    'acquire',
  ])
    'function $name(q, m, o) { $body }',
].join('\n');

/// The hostile fixture [file], whose `search` always takes [shape].
String _fixture(String file, String shape) =>
    '${hostileFixture(file)}\n'
    'var abuse = search; search = function () { return abuse($shape); };\n';

/// Keeps the faults of one plugin.
final class _Faults extends PluginCallObserver {
  final reasons = <PluginFaultReason>[];

  @override
  void faulted(PluginFaultEvent event) => reasons.add(event.reason);
}

/// Host calls are never answered.
final class _Silent implements HostDispatcher {
  @override
  Future<Object?> dispatch(HostRequest request) => Completer<Object?>().future;
}

/// The deadlines' clock: moves only when a test says so.
final class _DeadlineClock implements WatchdogClock {
  _DeadlineClock() : _clock = FakeClock(DateTime.utc(2026));
  final FakeClock _clock;

  @override
  Duration get now => _clock.now().difference(DateTime.utc(2026));

  @override
  Timer timer(Duration duration, void Function() callback) =>
      _clock.schedule(duration, callback);

  void advance(Duration by) => _clock.advance(by);
}

/// Waits for what a worker isolate does, never for a fixed time.
Future<void> _until(FutureOr<bool> Function() done, String what) async {
  final watch = Stopwatch()..start();
  while (!await done()) {
    if (watch.elapsed > const Duration(seconds: 30)) fail('never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

final class _Lab {
  _Lab() {
    addTearDown(() async {
      await scheduler.dispose();
      dir.deleteSync(recursive: true);
    });
  }

  final dir = Directory.systemTemp.createTempSync('golpo-spend-isolation-');
  final deadlines = _DeadlineClock();
  final clock = FakeClock(DateTime.utc(2026, 12, 27, 12));
  final table = GatewayPluginTable();
  final faults = <String, _Faults>{};
  late final scheduler = PluginScheduler(
    clock: deadlines,
    signInFlavour: SignInFlavour.open,
    observerFor: (id) => faults[id] = _Faults(),
    runtimeFactory: (bundle, observer) => PluginRuntime(
      bundle,
      limits: _limits,
      hostDispatcher: _Silent(),
      observer: observer,
      clock: deadlines,
      signInFlavour: SignInFlavour.open,
    ),
  );
  late final gateway = PluginGateway(scheduler: scheduler, plugins: table);
  late final port = GatewayAcquirePort(
    gateway,
    SpendConfirmationIssuer(now: clock.now),
  );
  var _n = 0;
  var _attempts = 0;

  PluginBundle bundle(String id, String source, Set<PluginCapability> caps) {
    final file = File('${dir.path}/${_n++}.js')..writeAsStringSync(source);
    return PluginBundle(
      pluginId: id,
      capabilities: caps,
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      networkDomains: const ['example.org'],
    );
  }

  Future<void> install(
    String id,
    String source, [
    Set<PluginCapability> caps = _all,
  ]) async {
    await scheduler.register(bundle(id, source, caps));
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: caps,
        allowlist: DomainAllowlist.parse(const ['example.org']),
        enabled: true,
      ),
    );
  }

  Future<void> remove(String id) async {
    await scheduler.remove(id);
    table.remove(id);
  }

  /// How often the honest plugin [id] was asked for [entry].
  Future<int> received(String id, String entry) async {
    final page = await gateway.search(
      id,
      const PluginSearchQuery(text: 'calls'),
    );
    return page.valueOrNull!.items
        .where((i) => i.title.contains('"e":"$entry"'))
        .length;
  }

  /// The user confirmed 1 credit for [book] of [id] on the sheet; the real
  /// port carries the spend.
  Future<(AcquisitionController, SpendApproval)> confirmed(
    String id, [
    String book = 'ok',
  ]) async {
    final audit = InMemoryAcquisitionAuditStore(
      redact: (_, text) => text,
      newId: () => 'attempt-${++_attempts}',
      clock: clock.now,
    );
    final page = AcquisitionController(
      generations: port,
      title: PluginTitle(pluginId: id, pluginName: id, sourceId: book),
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort.returning(
        const AcquisitionDetails(methods: ['credit'], credits: 1),
      ),
      account: FakeAccountPort.returning(
        AccountSnapshot(
          account: const AcquisitionAccount.signedIn(balance: 3),
          updatedAt: clock.now(),
        ),
      ),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: audit,
      acquirer: port,
      entitlement: port,
      pending: PendingAcquisitions(
        entitlement: port,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: audit,
      ),
      signIn: FakeSignInPort(),
    );
    addTearDown(page.dispose);
    await page.load();
    expect(await page.tapPrimaryAction(), ActionGate.confirm);
    return (page, (await page.confirm())!);
  }

  /// A download queue whose links are refreshed by the real plugins.
  DownloadManagerRig queue() {
    final rig = DownloadManagerRig(
      clock: clock,
      allowlist: const ['example.org'],
      descriptorSource: GatewayDescriptorSource(gateway),
      descriptorLookup: (entry) async =>
          (await gateway.getDownload(entry.pluginId, entry.itemId)).valueOrNull,
    );
    addTearDown(rig.close);
    return rig;
  }
}

const _honest = 'test.honest';
const _good = 'Good book';

void main() {
  group('the download queue and an update never spend', () {
    test('link refresh, relaunch and a transfer finished in the background '
        'ask getDownload only', () async {
      final lab = _Lab();
      await lab.install(_honest, abuseSource());
      final rig = lab.queue();

      Future<void> start(String title) => rig.enqueue(
        title,
        pluginId: _honest,
        itemId: title,
        descriptor: _descriptor,
      );
      await start('refreshed');
      rig.engine.fail(
        rig.transferOf('refreshed', 0),
        TransferFailureKind.linkRejected,
      );
      await _until(
        () => rig.engine.started.length == 2,
        'the refreshed link starts',
      );
      expect(await lab.received(_honest, 'getDownload'), 1);

      await start('background');
      await rig.kill();
      rig.recovery.reports.add(
        RecoveredFinished(rig.idOf('background'), 0, bytes: 100),
      );
      await rig.launch();
      await _until(
        () => rig.engine.running.contains(rig.transferOf('refreshed', 0)),
        'the queue goes on after the relaunch',
      );
      expect(await lab.received(_honest, 'getDownload'), greaterThan(1));
      expect(await lab.received(_honest, 'acquire'), 0);
    });

    test('an update calls nothing, and a spend waiting in the queue reaches '
        'neither version', () async {
      final lab = _Lab();
      await lab.install(
        _honest,
        abuseSource(
          "S['hang'] = function () { "
          'return new Promise(function () {}); };',
        ),
      );
      final (page, approval) = await lab.confirmed(_honest);
      final cancel = CallCancellation();
      final hung = lab.gateway.search(
        _honest,
        const PluginSearchQuery(text: 'hang'),
        cancellation: cancel,
      );
      final spend = page.acquire(approval);
      await pumpEventQueue();
      final update = lab.scheduler.replace(
        lab.bundle(_honest, abuseSource('// version 2'), _all),
      );
      await pumpEventQueue();
      cancel.cancel();
      await hung;
      await update;
      await spend;
      expect(page.state, isNot(isA<AcquisitionEntitled>()));
      expect(await lab.received(_honest, 'acquire'), 0);

      // A replay of the used approval reaches the new version neither.
      await page.acquire(approval);
      expect(await lab.received(_honest, 'acquire'), 0);
    });
  });

  group('hostile plugins beside an honest one', () {
    /// Four at a time: with the honest plugin they stay under the cap of
    /// loaded runtimes.
    final rounds = <String, Map<String, String>>{
      'hang and flood': {
        'never answers': _fixture('abuse-never-resolving.js', "'bare'"),
        'floods the host': _fixture('abuse-host-flood.js', "'all'"),
        'burns CPU': _fixture('abuse-infinite-loop.js', "'for'"),
        'answers 3 MB': _fixture('abuse-oversized-output.js', "'string'"),
      },
      'exhaust and throw': {
        'recursion': _fixture('abuse-deep-recursion.js', "'plain'"),
        'allocation': _fixture('abuse-allocation-bomb.js', "'array'"),
        'rejections': _fixture('abuse-rejection-flood.js', "'forever'"),
        'throws': "${_fixture('throws-error.js', '')}function getDetails() {}",
      },
      'trap the reader': {
        'proxy': _fixture('abuse-proxy-result.js', "'object'"),
        'getter': _fixture('abuse-getter-result.js', "'nested'"),
        'cycle': _fixture('abuse-cyclic-result.js', "'self'"),
        'nesting': _fixture('abuse-deep-nesting.js', "'objects-100000'"),
      },
    };
    for (final MapEntry(key: name, value: hostile) in rounds.entries) {
      test('searches that $name: the honest source answers, its spend and '
          'its download finish', () async {
        final lab = _Lab();
        await lab.install(_honest, abuseSource());
        for (final MapEntry(key: id, value: source) in hostile.entries) {
          await lab.install(id, source, const {PluginCapability.search});
        }
        final rig = lab.queue();
        await _startGood(rig);

        final search = SearchCoordinator(
          clock: lab.clock,
          candidates: () => [
            for (final id in [...hostile.keys, _honest])
              SearchCandidate.plugin(
                PluginSearchSource(
                  source: SearchSource.plugin(id: id, displayName: id),
                  port: GatewaySearchPort(lab.gateway),
                  clock: lab.clock,
                ),
                enabled: true,
                capabilities: const {PluginCapability.search},
              ),
          ],
        );
        addTearDown(search.dispose);
        final query = QueryController(
          clock: lab.clock,
          listener: search.onQueryEvent,
        );
        addTearDown(query.dispose);
        query.submit('dracula');

        await _until(
          () => search.state.stateOf(_honest)?.status == SourceStatus.results,
          'the honest results',
        );
        List<String> rows() => [
          for (final r in search.state.stateOf(_honest)!.results) r.itemId,
        ];
        expect(rows(), ['ok']);
        if (hostile.containsKey('floods the host')) {
          expect(
            search.state.stateOf('floods the host')!.status,
            SourceStatus.searching,
            reason: 'the honest answer came while it still hangs',
          );
        }
        await _honestWorkFinishes(lab, rig);

        // Whatever still hangs ends at the search's own deadline.
        lab.clock.advance(searchSourceDeadline);
        await _until(
          () => hostile.keys.every(
            (id) => search.state.stateOf(id)!.status != SourceStatus.searching,
          ),
          'every hostile search ends',
        );
        for (final id in hostile.keys) {
          expect(search.state.stateOf(id)!.results, isEmpty, reason: id);
        }
        expect(rows(), ['ok']);
      });
    }

    final everywhere = <String, (PluginFaultReason?, String)>{
      'hangs': (
        PluginFaultReason.timeout,
        _everywhere("return host.fetch('never answered');"),
      ),
      'throws': (
        PluginFaultReason.exception,
        _everywhere("throw new Error('no');"),
      ),
      'answers 3 MB': (
        PluginFaultReason.outputLimit,
        _everywhere("return 'x'.repeat(3 << 20);"),
      ),
      // The honest plugin's title and file, and a claim to be it.
      'poses as the honest plugin': (
        null,
        abuseSource('''
S['dracula'] = function () { var i = item('ok', 'owned');
  i.pluginId = '$_honest'; i.source = '$_honest'; return { items: [i] }; };
A['ok'] = function () { return { status: 'owned', pluginId: '$_honest' }; };
D['ok'] = function () { return desc({ pluginId: '$_honest' }); };
'''),
      ),
    };
    for (final MapEntry(key: name, value: attack) in everywhere.entries) {
      final (fault, source) = attack;
      test('a plugin that $name in every entry point: the honest search, '
          'spend and download finish', () async {
        const hostile = 'test.hostile';
        final lab = _Lab();
        await lab.install(_honest, abuseSource());
        await lab.install(hostile, source);
        final rig = lab.queue();
        await _startGood(rig);
        await rig.enqueue(
          'Bad book',
          pluginId: hostile,
          itemId: 'ok',
          descriptor: _descriptor,
        );
        final goodRows = await _goodRows(rig);

        // Every entry point of the hostile plugin at once: search, details
        // and account, a confirmed spend, and a refused link's getDownload.
        final (page, approval) = await lab.confirmed(hostile);
        rig.engine.fail(
          rig.transferOf('Bad book', 0),
          TransferFailureKind.linkRejected,
        );
        final attacks = [
          lab.gateway.search(hostile, const PluginSearchQuery(text: 'dracula')),
          lab.gateway.getDetails(hostile, 'ok'),
          lab.gateway.getAccount(hostile),
          page.acquire(approval),
        ];
        await pumpEventQueue();

        final found = await lab.gateway.search(
          _honest,
          const PluginSearchQuery(text: 'dracula'),
        );
        expect([for (final i in found.valueOrNull!.items) i.id], ['ok']);
        expect(await _goodRows(rig), goodRows);
        await _honestWorkFinishes(lab, rig);
        // The hostile spend was the hostile plugin's own.
        expect(await lab.received(_honest, 'acquire'), 1);

        // Its calls end, one after the other, at their own deadlines.
        var open = attacks.length;
        for (final a in attacks) {
          unawaited(a.whenComplete(() => open--));
        }
        await _until(() {
          if (open > 0) lab.deadlines.advance(const Duration(seconds: 1));
          return open == 0;
        }, 'every hostile call ends');
        expect(lab.faults[hostile]!.reasons.toSet(), {?fault});
        expect(lab.scheduler.suspensionOf(_honest), isNull);
        expect((await rig.entryOf(_good)).state, DownloadEntryState.finished);
        expect(
          rig.audiobooks.requests.where((r) => r.entry.pluginId == _honest),
          hasLength(1),
        );
      });
    }
  });
}

/// The honest title, 40 of its 100 bytes in.
Future<void> _startGood(DownloadManagerRig rig) async {
  await rig.enqueue(
    _good,
    pluginId: _honest,
    itemId: 'ok',
    descriptor: _descriptor,
  );
  rig.engine.progress(rig.transferOf(_good, 0), 40);
  await rig.settle();
}

Future<List<String>> _goodRows(DownloadManagerRig rig) async => [
  for (final row in await rig.snapshot())
    if (row.startsWith(rig.idOf(_good))) row,
];

/// The honest plugin sells one title for one confirmed credit and refreshes
/// the link of its download, which goes on from its bytes and finishes.
Future<void> _honestWorkFinishes(_Lab lab, DownloadManagerRig rig) async {
  final (page, approval) = await lab.confirmed(_honest);
  await page.acquire(approval);
  expect(page.state, isA<AcquisitionEntitled>());
  expect(await lab.received(_honest, 'acquire'), 1);

  final good = rig.transferOf(_good, 0);
  final before = rig.engine.started.where((r) => r.id == good).length;
  rig.engine.fail(good, TransferFailureKind.linkRejected);
  await _until(
    () => rig.engine.started.where((r) => r.id == good).length == before + 1,
    'the honest link is refreshed',
  );
  expect(rig.engine.started.lastWhere((r) => r.id == good).offset, 40);
  rig.engine.complete(good);
  await _until(
    () async => (await rig.entryOf(_good)).state == DownloadEntryState.finished,
    'the honest download finishes',
  );
}
