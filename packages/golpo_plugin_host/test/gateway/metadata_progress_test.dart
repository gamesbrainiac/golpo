// Metadata lookup truncation and progress sync (task 4.10 of
// add-plugin-runtime): real QuickJS plugins through the real gateway, fake
// library ports, an injected clock.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
late _Sink _sink;
var _n = 0;
var _clock = DateTime.utc(2026, 12, 10, 12);

DateTime _t(int minute) => DateTime.utc(2026, 12, 1, 10, minute);

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);

  List<PluginLogEntry> of(String id, String message) => [
    for (final e in entries)
      if (e.pluginId == id && e.message == message) e,
  ];
}

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// A plugin configured by JSON: `pull` (entries returned), `pullFail` and
/// `pushFail` (a list of failures to throw on the next calls, consumed in
/// order; `null` entries succeed), `acceptHalf`.
String _source({
  List<Map<String, Object?>> pull = const [],
  List<String?> pullFail = const [],
  List<String?> pushFail = const [],
  bool acceptHalf = false,
  int metadataCount = 25,
}) =>
    '''
var PULL = ${jsonEncode(pull)};
var PULL_FAIL = ${jsonEncode(pullFail)};
var PUSH_FAIL = ${jsonEncode(pushFail)};
var ACCEPT_HALF = $acceptHalf;
function fail(kind) {
  if (kind === 'offline') throw host.PluginError('network', 'x', { reason: 'offline' });
  if (kind === 'rate') throw host.PluginError('rate-limited', 'x', { retryAfterSeconds: 120 });
  if (kind === 'rate-default') throw host.PluginError('rate-limited', 'x');
  throw host.PluginError('auth-required', 'x');
}
async function lookupMetadata(q) {
  var all = [];
  for (var i = 0; i < $metadataCount; i++) {
    all.push({ id: 'c' + i, title: 'T' + i, authors: ['A'], availability: 'free', confidence: i / 100 });
  }
  return all;
}
async function pushProgress(entries) {
  var small = entries.length <= 50;
  host.log.info('push', { n: entries.length, ids: small ? entries.map(function (e) { return e.bookId; }) : [],
    entries: small ? entries : [] });
  var f = PUSH_FAIL.shift();
  if (f) fail(f);
  return { accepted: ACCEPT_HALF ? Math.floor(entries.length / 2) : entries.length };
}
async function pullProgress(since) {
  host.log.info('pull', { since: since });
  var f = PULL_FAIL.shift();
  if (f) fail(f);
  return PULL;
}
''';

Future<String> _install(
  String source, {
  Set<PluginCapability> capabilities = const {
    PluginCapability.metadata,
    PluginCapability.progressSync,
  },
}) async {
  final id = 'test.sync.p${_n++}';
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(source);
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const ['example.org'],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(const ['example.org']),
    ),
  );
  return id;
}

Map<String, Object?> _remote(
  String id,
  double pos,
  DateTime at, {
  bool f = false,
}) => {
  'bookId': id,
  'positionSeconds': pos,
  'finished': f,
  'updatedAt': at.toIso8601String(),
};

final class _Library implements OwnedBooksPort, LocalProgressPort {
  final books = <String, ({String plugin, PluginOwnedBook book})>{};
  final applied = <String>[];

  void add(
    String plugin,
    String local,
    String remoteId,
    double pos,
    DateTime? at, {
    bool finished = false,
  }) {
    books[local] = (
      plugin: plugin,
      book: PluginOwnedBook(
        localBookId: local,
        pluginBookId: remoteId,
        positionSeconds: pos,
        finished: finished,
        updatedAt: at,
      ),
    );
  }

  PluginOwnedBook get(String local) => books[local]!.book;

  @override
  Future<List<PluginOwnedBook>> ownedBooks(String pluginId) async => [
    for (final e in books.values)
      if (e.plugin == pluginId) e.book,
  ];

  @override
  Future<void> applyRemote(
    String pluginId,
    String localBookId, {
    required double positionSeconds,
    required bool finished,
    required DateTime updatedAt,
  }) async {
    applied.add(localBookId);
    final old = books[localBookId]!;
    books[localBookId] = (
      plugin: old.plugin,
      book: PluginOwnedBook(
        localBookId: localBookId,
        pluginBookId: old.book.pluginBookId,
        positionSeconds: positionSeconds,
        finished: finished,
        updatedAt: updatedAt,
      ),
    );
  }

  /// Simulates the user listening.
  void play(String local, double pos, DateTime at) {
    final old = books[local]!;
    books[local] = (
      plugin: old.plugin,
      book: PluginOwnedBook(
        localBookId: local,
        pluginBookId: old.book.pluginBookId,
        positionSeconds: pos,
        finished: old.book.finished,
        updatedAt: at,
      ),
    );
  }
}

final class _Net implements SyncConnectivity {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;
}

({
  ProgressSyncService service,
  _Library lib,
  _Net net,
  InMemoryProgressSyncState state,
})
_rig() {
  final lib = _Library();
  final net = _Net();
  final state = InMemoryProgressSyncState();
  return (
    service: ProgressSyncService(
      gateway: _gateway,
      books: lib,
      local: lib,
      connectivity: net,
      state: state,
      now: () => _clock,
    ),
    lib: lib,
    net: net,
    state: state,
  );
}

List<Map<String, Object?>> _pushes(String id) => [
  for (final e in _sink.of(id, 'push')) e.fields!,
];

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-sync-test');
    _sink = _Sink();
    _table = GatewayPluginTable();
    _scheduler = PluginScheduler(
      logSink: _sink,
      signInFlavour: SignInFlavour.open,
    );
    _gateway = PluginGateway(
      scheduler: _scheduler,
      plugins: _table,
      logSink: _sink,
      now: () => _clock,
    );
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  setUp(() => _clock = DateTime.utc(2026, 12, 10, 12));

  group('metadata lookup', () {
    const query = PluginMetadataQuery(
      title: 'Dracula',
      authors: ['Bram Stoker'],
    );

    test('keeps the first 10 of 25 in plugin order, ordered by confidence, and logs it', () async {
      final id = await _install(_source());
      final result = await _gateway.lookupMetadata(id, query);
      final list = result.valueOrNull!;
      expect(list, hasLength(10));
      // The first ten in plugin order (c0..c9), highest confidence first.
      expect(list.map((c) => c.id), [for (var i = 9; i >= 0; i--) 'c$i']);
      expect((result as GatewaySuccess).issueCount, 1);
      final log = _sink.entries.lastWhere(
        (e) => e.pluginId == id && e.fromHost,
      );
      expect(log.level, PluginLogLevel.warn);
      expect(log.entryPoint, 'lookupMetadata');
      expect((log.fields!['byReason']! as Map)['too-many'], 1);
    });

    test('exactly 10 candidates are kept without a log entry', () async {
      final id = await _install(_source(metadataCount: 10));
      final result = await _gateway.lookupMetadata(id, query);
      expect(result.valueOrNull, hasLength(10));
      expect((result as GatewaySuccess).issueCount, 0);
    });

    test('a plugin without the metadata capability is not called', () async {
      final id = await _install(
        _source(),
        capabilities: const {PluginCapability.progressSync},
      );
      final error = (await _gateway.lookupMetadata(id, query)).errorOrNull!;
      expect(error.code, GatewayErrorCode.unsupported);
    });
  });

  group('progress sync', () {
    test('pushes only the plugin\'s own books that changed', () async {
      final id = await _install(_source());
      final other = await _install(_source());
      final r = _rig();
      r.lib
        ..add(id, 'l1', 'r1', 10, _t(5))
        ..add(id, 'l2', 'r2', 20, _t(6))
        ..add(id, 'l3', 'r3', 0, null) // never played
        ..add(other, 'l4', 'r4', 30, _t(7));
      final report = await r.service.sync(id);
      expect(report.outcome, ProgressSyncOutcome.synced);
      expect(report.pushed, 2);
      expect(_pushes(id).single['ids'], ['r1', 'r2']);
      expect(_pushes(other), isEmpty);

      // Nothing changed: nothing is pushed.
      await r.service.sync(id);
      expect(_pushes(id), hasLength(1));

      // One book is played again: only it is pushed.
      r.lib.play('l2', 25, _t(9));
      await r.service.sync(id);
      expect(_pushes(id), hasLength(2));
      expect(_pushes(id).last['ids'], ['r2']);
      final entry = (_pushes(id).last['entries']! as List).single as Map;
      expect(entry['positionSeconds'], 25);
      expect(entry['updatedAt'], _t(9).toIso8601String());
    });

    test(
      'entries for books that are not the plugin\'s change nothing',
      () async {
        final other = await _install(_source());
        final id = await _install(
          _source(
            pull: [
              _remote('r1', 50, _t(30)),
              _remote('r4', 99, _t(30)),
              _remote('unknown', 99, _t(30)),
            ],
          ),
        );
        final r = _rig();
        r.lib
          ..add(id, 'l1', 'r1', 10, _t(5))
          ..add(other, 'l4', 'r4', 30, _t(7));
        final report = await r.service.sync(id);
        expect(report.applied, 1);
        expect(report.ignoredForeign, 2);
        expect(r.lib.applied, ['l1']);
        expect(r.lib.get('l4').positionSeconds, 30);
      },
    );

    test(
      'latest wins: newer remote replaces local, newer local is pushed',
      () async {
        final id = await _install(
          _source(
            pull: [
              _remote('r1', 100, _t(20), f: true), // newer than local
              _remote('r2', 5, _t(10)), // older than local
              _remote('r3', 7, _t(15)), // tie
              _remote('r4', 1, _t(15)), // never played locally
            ],
          ),
        );
        final r = _rig();
        r.lib
          ..add(id, 'l1', 'r1', 10, _t(5))
          ..add(id, 'l2', 'r2', 60, _t(12))
          ..add(id, 'l3', 'r3', 70, _t(15))
          ..add(id, 'l4', 'r4', 0, null);
        final report = await r.service.sync(id);
        expect(report.applied, 2);
        expect(report.keptLocal, 2);
        expect(r.lib.get('l1').positionSeconds, 100);
        expect(r.lib.get('l1').finished, isTrue);
        expect(r.lib.get('l1').updatedAt, _t(20));
        expect(r.lib.get('l2').positionSeconds, 60);
        expect(r.lib.get('l3').positionSeconds, 70);
        expect(r.lib.get('l4').positionSeconds, 1);
        // Local wins are pushed; remote wins are not pushed back.
        expect(_pushes(id).single['ids'], ['r2', 'r3']);
      },
    );

    test('an equal remote position only records agreement', () async {
      final id = await _install(_source(pull: [_remote('r1', 10, _t(20))]));
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final report = await r.service.sync(id);
      expect(report.applied, 0);
      expect(_pushes(id), isEmpty);
    });

    test('the pull watermark advances only after a pull is applied', () async {
      final id = await _install(
        _source(pull: [_remote('r1', 50, _t(30))], pullFail: ['offline']),
      );
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final first = await r.service.sync(id);
      expect(first.outcome, ProgressSyncOutcome.deferredOffline);
      expect((await r.state.load(id)).pullWatermark, isNull);
      await r.service.sync(id);
      expect((await r.state.load(id)).pullWatermark, _t(30));
      await r.service.sync(id);
      final since = [for (final e in _sink.of(id, 'pull')) e.fields!['since']];
      expect(since, [null, null, _t(30).toIso8601String()]);
    });

    test(
      'offline: the plugin is not called, then it is on connectivity',
      () async {
        final id = await _install(_source(pull: [_remote('r1', 50, _t(30))]));
        final r = _rig();
        r.lib.add(id, 'l1', 'r2', 10, _t(5));
        r.lib.add(id, 'l2', 'r1', 1, _t(1));
        r.net.online = false;
        final report = await r.service.sync(id);
        expect(report.outcome, ProgressSyncOutcome.deferredOffline);
        expect(_sink.of(id, 'push'), isEmpty);
        expect(_sink.of(id, 'pull'), isEmpty);
        expect(await r.service.connectivityRestored(), hasLength(1));
        expect(_sink.of(id, 'pull'), isEmpty, reason: 'still offline');
        r.net.online = true;
        final reports = await r.service.connectivityRestored();
        expect(reports[id]!.outcome, ProgressSyncOutcome.synced);
        expect(_pushes(id).single['ids'], ['r2']);
        expect(r.lib.get('l2').positionSeconds, 50);
        expect((await r.state.load(id)).deferred, isFalse);
        expect(await r.service.connectivityRestored(), isEmpty);
      },
    );

    test('a network failure during push keeps the books pending', () async {
      final id = await _install(_source(pushFail: ['offline']));
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final first = await r.service.sync(id);
      expect(first.outcome, ProgressSyncOutcome.deferredOffline);
      expect(first.pushed, 0);
      final second = await r.service.connectivityRestored();
      expect(second[id]!.pushed, 1);
      expect(_pushes(id), hasLength(2));
    });

    test('a rate limit is honoured until retry-after has passed', () async {
      final id = await _install(_source(pullFail: ['rate']));
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final first = await r.service.sync(id);
      expect(first.outcome, ProgressSyncOutcome.rateLimited);
      expect(first.retryAt, _clock.add(const Duration(seconds: 120)));
      _clock = _clock.add(const Duration(seconds: 119));
      final early = await r.service.sync(id);
      expect(early.outcome, ProgressSyncOutcome.rateLimited);
      expect(_sink.of(id, 'pull'), hasLength(1));
      _clock = _clock.add(const Duration(seconds: 2));
      final later = await r.service.sync(id);
      expect(later.outcome, ProgressSyncOutcome.synced);
      expect(_pushes(id).single['ids'], ['r1']);
    });

    test('a rate limit without retry-after waits the default', () async {
      final id = await _install(_source(pushFail: ['rate-default']));
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final report = await r.service.sync(id);
      expect(report.retryAt, _clock.add(progressSyncDefaultBackoff));
    });

    test('other failures are reported and leave books pending', () async {
      final id = await _install(_source(pushFail: ['auth']));
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final report = await r.service.sync(id);
      expect(report.outcome, ProgressSyncOutcome.failed);
      expect(report.error!.code, GatewayErrorCode.authRequired);
      expect((await r.service.sync(id)).pushed, 1);
    });

    test('a partly accepted push stays pending', () async {
      final id = await _install(_source(acceptHalf: true));
      final r = _rig();
      r.lib
        ..add(id, 'l1', 'r1', 10, _t(5))
        ..add(id, 'l2', 'r2', 10, _t(5));
      final report = await r.service.sync(id);
      expect(report.pushed, 1);
      expect(report.pushRejected, 2);
      await r.service.sync(id);
      expect(_pushes(id), hasLength(2));
    });

    test('more than 1000 changed books are pushed in batches', () async {
      final id = await _install(_source());
      final r = _rig();
      for (var i = 0; i < 2500; i++) {
        r.lib.add(id, 'l$i', 'r$i', 1, _t(5));
      }
      final report = await r.service.sync(id);
      expect(report.pushed, 2500);
      expect([for (final p in _pushes(id)) p['n']], [1000, 1000, 500]);
    });

    test(
      'a plugin without the progress capability is skipped without a call',
      () async {
        final id = await _install(
          _source(),
          capabilities: const {PluginCapability.metadata},
        );
        final r = _rig();
        r.lib.add(id, 'l1', 'r1', 10, _t(5));
        final report = await r.service.sync(id);
        expect(report.outcome, ProgressSyncOutcome.skipped);
        expect(_sink.of(id, 'push'), isEmpty);
        expect(
          (await r.service.sync('nope')).outcome,
          ProgressSyncOutcome.skipped,
        );
      },
    );

    test('concurrent syncs of one plugin coalesce', () async {
      final id = await _install(_source());
      final r = _rig();
      r.lib.add(id, 'l1', 'r1', 10, _t(5));
      final a = r.service.sync(id);
      final b = r.service.sync(id);
      expect(identical(a, b), isTrue);
      await Future.wait([a, b]);
      expect(_pushes(id), hasLength(1));
      expect(_sink.of(id, 'pull'), hasLength(1));
      await r.service.sync(id);
      expect(_sink.of(id, 'pull'), hasLength(2));
    });
  });
}
