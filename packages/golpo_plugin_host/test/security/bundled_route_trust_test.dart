/// The trust pipeline for the plugins both flavours can install: bundled
/// first-party plugins (add-open-distribution task 1.18; build-flavours
/// spec, "Safety behaviour is identical in both flavours"; plugin-management
/// spec, "Revocation", "Updates with permission re-consent", "Removal with
/// data wipe", "Bundled first-party plugins").
///
/// Everything runs through one real [PluginHost] (the app's composition)
/// whose only install route is the app build's bundled catalog: the start
/// sequence seeds and updates it, "Restore built-in plugins" reinstalls it.
/// An app release is a restart with another catalog, another shipped
/// revocation list or other first-party keys. No file, link or repository
/// source is used, so this file runs unchanged with the store flavour's
/// defines and is compared by `make flavour-parity`.
///
/// `trust_pipeline_test.dart` attacks the same joints through file and link
/// installs (open flavour only); this file is its bundled-route version for
/// what a store build has. Every key is a TEST ONLY key.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/host_world.dart' show NoSignInPresenter;
import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _id = 'org.golpo.builtin';
const _reason = 'malicious behaviour';

/// A plugin that stores through every host service it may use when asked.
const _source = '''
async function search(q, page) {
  if (q.text === 'store') {
    await host.storage.set('history', 'seen');
    await host.secureStorage.set('token', 'secret-token');
    host.log.info('stored');
  }
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

late TestSigningKey _fp;
late TestSigningKey _fp2;
late TestSigningKey _pub;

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

final class _Catalog implements BundledPluginCatalog {
  _Catalog(this._packages);
  final List<BundledPluginPackage> _packages;

  @override
  Future<List<BundledPluginPackage>> packages() async => [..._packages];

  @override
  Future<Set<String>> reservedIds() async => {for (final p in _packages) p.id};
}

/// One device: database, install root, keychain, and what the installed app
/// build ships (bundled plugins, revocation list, first-party keys).
final class _Device {
  _Device._(this.db, this.tmp, this.root);

  static Future<_Device> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final tmp = Directory.systemTemp.createTempSync('golpo-bundled-trust-');
    final root = Directory('${tmp.path}/root')..createSync();
    return _Device._(db, tmp, root);
  }

  final LibraryDatabase db;
  final Directory tmp;
  final Directory root;
  final keychain = InMemorySecureKeyValueStore();
  final catalog = <BundledPluginPackage>[];

  late FirstPartyKeys keys = FirstPartyKeys.of([_fp.key], productBuild: false);
  Future<List<int>?> Function() shipped = () async => null;

  PluginHost? _host;
  PluginHostReady? handle;

  PluginHost get host => _host!;

  /// The app build bundles [bytes] as [id] at [version] (replacing any
  /// earlier entry of [id]).
  void bundle(String id, String version, List<int> bytes) {
    final copy = Uint8List.fromList(bytes);
    catalog
      ..removeWhere((p) => p.id == id)
      ..add(
        BundledPluginPackage(
          id: id,
          version: version,
          open: () => Stream.value(Uint8List.fromList(copy)),
        ),
      );
  }

  /// The app (re)starts as the app does: a new host over the same data.
  /// [bundledConsent] null is what the app passes (newer bundled versions
  /// that need approval are declined and held).
  Future<PluginHostReady> launch({ConsentHook? bundledConsent}) async {
    await _host?.dispose();
    final h = _host = PluginHost(
      database: db,
      root: root,
      firstPartyKeys: () async => keys,
      revocationList: () => shipped(),
      catalog: _Catalog(catalog),
      secureStore: keychain,
      signInPresenter: NoSignInPresenter(),
      appVersion: '1.0.0',
      productBuild: false,
      bundledUpdateConsent: bundledConsent,
    );
    final started = await h.start();
    expect(started, isA<PluginHostReady>(), reason: '$started');
    return handle = started as PluginHostReady;
  }

  BundledSeedResult seeded(String id) => handle!.seeding!.of(id)!;

  List<RevocationListFailure> get failures => handle!.revocation.load.failures;

  Future<void> close() async {
    await _host?.dispose();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}

var _serial = 0;

/// A bundle of its own (another hash) on every call.
List<int> _freshBundle() => utf8.encode('$_source// build ${_serial++}\n');

/// A package of [id] at [version] signed by [by] (first-party by default).
Future<Uint8List> _package({
  String id = _id,
  String version = '1.0.0',
  TestSigningKey? by,
  List<String> network = const ['librivox.org'],
  List<int>? bundle,
}) async => buildZip(
  await signedPackageEntries(
    by ?? _fp,
    withIcon: false,
    bundle: bundle ?? _freshBundle(),
    overrides: {
      'id': id,
      'apiVersion': '1.0',
      'version': version,
      'capabilities': ['search'],
      'permissions': {'network': network, 'secureStorage': true},
    },
  ),
);

/// A revocation list file signed by the first-party key.
Future<Uint8List> _list(
  int sequence, {
  List<Map<String, Object?>> packages = const [],
  List<Map<String, Object?>> plugins = const [],
}) => signRevocationList(
  RevocationList.body(sequence: sequence, packages: packages, plugins: plugins),
  _fp,
);

Map<String, Object?> _revokeBundle(String sha) => {
  'bundleSha256': sha,
  'reason': _reason,
};

Map<String, Object?> _revokePlugin(String id, [List<String>? versions]) => {
  'pluginId': id,
  'versions': ?versions,
  'reason': _reason,
};

/// Records every consent request and answers [answer].
final class _Consents {
  _Consents([this.answer = ConsentDecision.accept]);
  final ConsentDecision answer;
  final requests = <ConsentRequest>[];

  Future<ConsentDecision> call(ConsentRequest r) async {
    requests.add(r);
    return answer;
  }
}

typedef _Snapshot = (InstallState, Map<String, String>);

void main() {
  late _Device d;

  setUpAll(() async {
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _fp2 = await TestSigningKey.fromLabel(
      'TEST ONLY golpo bundled route successor first-party key',
    );
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
  });

  setUp(() async {
    d = await _Device.create();
    addTearDown(d.close);
  });

  Future<_Snapshot> capture() async =>
      (await InstallState.capture(d.root, d.db), Map.of(d.keychain.items));

  Future<void> expectUnchanged(_Snapshot before) async {
    await expectNoResidue(d.root, d.db, before.$1);
    expect(d.keychain.items, before.$2, reason: 'keychain changed');
  }

  Future<void> storeThroughHost(String id) async {
    final result = await d.host.gateway.search(
      id,
      const PluginSearchQuery(text: 'store'),
    );
    expect(result, isA<GatewaySuccess<PluginSearchPage>>(), reason: '$result');
    await d.host.logs.flush();
  }

  Future<int> kvRows(String id) async =>
      (await d.db
              .customSelect(
                'SELECT 1 FROM plugin_kv WHERE plugin_id = ?',
                variables: [Variable<String>(id)],
              )
              .get())
          .length;

  Iterable<String> keychainOf(String id) =>
      d.keychain.items.keys.where((k) => k.contains(id));

  void expectLocked(String id) {
    final state = d.host.state.stateOf(id);
    expect(state, isA<PluginLocked>(), reason: '$id: $state');
    expect((state! as PluginLocked).message, 'Disabled by Golpo: $_reason');
    expect(d.host.scheduler.pluginIds, isNot(contains(id)));
  }

  void expectEnabled(String id) {
    expect(d.host.state.stateOf(id), isA<PluginEnabled>(), reason: id);
    expect(d.host.scheduler.pluginIds, contains(id));
  }

  Future<void> expectCannotRun(String id, String reason) async {
    final result = await d.host.gateway.search(
      id,
      const PluginSearchQuery(text: 'store'),
    );
    final error = (result as GatewayFailure<PluginSearchPage>).error;
    expect(error.code, GatewayErrorCode.disabled);
    expect(error.reason, reason);
  }

  /// Nothing of [id] is left but its seeding marker, which removal keeps so
  /// that a removed bundled plugin stays removed.
  Future<void> expectRemoved(String id) async {
    await expectNoTraceOf(
      d.root,
      d.db,
      id,
      retained: const {bundledSeededTable},
    );
    expect(await d.host.seeds.isSeeded(id), isTrue);
  }

  Future<String> installedVersion(String id) async =>
      (await d.host.installed.byId(id))!.version;

  // ===========================================================================
  group('a newer bundled version after an app update', () {
    setUp(() async {
      d.shipped = () async => _list(1);
      d.bundle(_id, '1.0.0', await _package());
      await d.launch();
      expect(d.seeded(_id).status, BundledSeedStatus.installed);
      await storeThroughHost(_id);
    });

    test('with no permission change it is applied without asking and the '
        'plugin keeps its data', () async {
      d.bundle(_id, '1.1.0', await _package(version: '1.1.0'));
      final asked = _Consents();
      await d.launch(bundledConsent: asked.call);
      final result = d.seeded(_id);
      expect(result.status, BundledSeedStatus.updateHandled);
      expect(result.outcome, isA<Updated>());
      expect((result.outcome! as Updated).consentAsked, isFalse);
      expect(asked.requests, isEmpty);
      expect(await installedVersion(_id), '1.1.0');
      expectEnabled(_id);
      expect(await kvRows(_id), 1);
      expect(keychainOf(_id), isNotEmpty);
    });

    test('one that adds a domain is never applied without approval: the app '
        'holds it, and the request lists only the added domain', () async {
      final wider = await _package(
        version: '1.1.0',
        network: const ['librivox.org', 'cdn.example.org'],
      );
      d.bundle(_id, '1.1.0', wider);
      final before = await capture();

      // What the app passes: no hook, so the update path declines.
      await d.launch();
      expect(d.seeded(_id).status, BundledSeedStatus.updateHandled);
      expect(d.seeded(_id).outcome, isA<InstallCancelled>());
      expect(await installedVersion(_id), '1.0.0');
      expectEnabled(_id);
      await expectUnchanged(before);

      final declined = _Consents(ConsentDecision.decline);
      await d.launch(bundledConsent: declined.call);
      final update = declined.requests.single.update!;
      expect(update.installedVersion, '1.0.0');
      expect(update.fullConsent, isFalse);
      expect(update.diff.addedNetworkDomains, ['cdn.example.org']);
      expect(declined.requests.single.trust, TrustLevel.firstParty);
      await expectUnchanged(before);

      final approved = _Consents();
      await d.launch(bundledConsent: approved.call);
      expect(approved.requests, hasLength(1));
      expect(d.seeded(_id).outcome, isA<Updated>());
      expect(await installedVersion(_id), '1.1.0');
      expectEnabled(_id);
      expect(await kvRows(_id), 1);
    });

    test('signed by a successor first-party key the app now ships, it is '
        'accepted without asking and the pin moves to that key', () async {
      d.keys = FirstPartyKeys.of([_fp.key, _fp2.key], productBuild: false);
      d.bundle(_id, '1.1.0', await _package(version: '1.1.0', by: _fp2));
      final asked = _Consents();
      await d.launch(bundledConsent: asked.call);
      expect(d.seeded(_id).outcome, isA<Updated>());
      expect(asked.requests, isEmpty);
      final record = (await d.host.installed.byId(_id))!;
      expect(record.version, '1.1.0');
      expect(record.trust, TrustLevel.firstParty);
      expect((await d.host.updater.trustStore.pinFor(_id))!.key, _fp2.key);
      expect(await kvRows(_id), 1);
    });

    test('signed by a key that is not first-party, it is refused without '
        'asking and nothing changes', () async {
      d.bundle(_id, '1.1.0', await _package(version: '1.1.0', by: _pub));
      final before = await capture();
      final asked = _Consents();
      await d.launch(bundledConsent: asked.call);
      // Store refuses the trust level before the pin is read, open reaches
      // the pin, which refuses the other key: both refuse, ask nothing and
      // change nothing.
      expect(
        d.seeded(_id).outcome,
        anyOf(
          isA<TrustNotAllowed>(),
          isA<PublisherRefused>().having(
            (o) => o.decision,
            'decision',
            isA<DifferentPublisher>(),
          ),
        ),
      );
      expect(asked.requests, isEmpty);
      expect(await installedVersion(_id), '1.0.0');
      expectEnabled(_id);
      await expectUnchanged(before);
    });
  });

  // ===========================================================================
  group('a revoked bundled plugin', () {
    late List<int> bundle;
    late InstalledPlugin victim;

    setUp(() async {
      d.shipped = () async => _list(1);
      bundle = _freshBundle();
      d.bundle(_id, '1.0.0', await _package(bundle: bundle));
      await d.launch();
      victim = (await d.host.installed.byId(_id))!;
      expect(victim.sourceKind, InstallSourceKind.bundled);
      await storeThroughHost(_id);
    });

    /// The next app release ships a list with these entries.
    Future<void> revoke({
      List<Map<String, Object?>> packages = const [],
      List<Map<String, Object?>> plugins = const [],
    }) async {
      final next = await _list(2, packages: packages, plugins: plugins);
      d.shipped = () async => next;
      await d.launch();
      expect(d.failures, isEmpty);
    }

    /// Removes the plugin (allowed while it is locked); "Restore built-in
    /// plugins" then refuses the bundled package with [matcher] and writes
    /// nothing.
    Future<void> expectRestoreRefused(Matcher matcher) async {
      expect(await d.host.remove(_id), isA<Removed>());
      await expectRemoved(_id);
      expect(keychainOf(_id), isEmpty);
      final before = await capture();
      final report = await d.host.restoreBuiltIns();
      expect(report.of(_id)!.status, BundledSeedStatus.failed);
      expect(report.of(_id)!.outcome, matcher);
      await expectUnchanged(before);
      await expectRemoved(_id);
    }

    test('by its package hash: it does not run, cannot be switched on, a '
        'newer bundled version with the same bundle is refused, and restore '
        'does not bring it back', () async {
      await revoke(packages: [_revokeBundle(victim.bundleSha256)]);
      expectLocked(_id);
      await expectCannotRun(_id, 'revoked');
      expect(await d.host.state.enable(_id), isA<EnableRefused>());

      d.bundle(_id, '2.0.0', await _package(version: '2.0.0', bundle: bundle));
      final before = await capture();
      await d.launch();
      expect(d.seeded(_id).outcome, isA<PackageRevoked>());
      expectLocked(_id);
      await expectUnchanged(before);

      await expectRestoreRefused(isA<PackageRevoked>());
    });

    test('by its plugin id: it is locked and restore refuses a rebuilt '
        'bundle under a new version', () async {
      await revoke(plugins: [_revokePlugin(_id)]);
      expectLocked(_id);
      await expectCannotRun(_id, 'revoked');
      d.bundle(_id, '3.0.0', await _package(version: '3.0.0'));
      await expectRestoreRefused(isA<PackageRevoked>());
    });

    test('by one version: a bundled update to that version is refused while '
        'the running version keeps running; a later version is '
        'applied', () async {
      await revoke(
        plugins: [
          _revokePlugin(_id, ['1.1.0']),
        ],
      );
      expectEnabled(_id);
      d.bundle(_id, '1.1.0', await _package(version: '1.1.0'));
      await d.launch();
      expect(d.seeded(_id).outcome, isA<PackageRevoked>());
      expect(await installedVersion(_id), '1.0.0');
      expectEnabled(_id);

      d.bundle(_id, '1.2.0', await _package(version: '1.2.0'));
      await d.launch();
      expect(d.seeded(_id).outcome, isA<Updated>());
      expect(await installedVersion(_id), '1.2.0');
      expectEnabled(_id);
    });

    test('a tampered, rolled back or withheld list keeps the lock and writes '
        'nothing', () async {
      final inForce = await _list(
        2,
        packages: [_revokeBundle(victim.bundleSha256)],
      );
      d.shipped = () async => inForce;
      await d.launch();
      expectLocked(_id);
      final before = await capture();

      final tampered = jsonDecode(utf8.decode(inForce)) as Map<String, Object?>;
      (tampered['list']! as Map<String, Object?>)['packages'] = <Object?>[];
      for (final (shipped, failure) in [
        (utf8.encode(jsonEncode(tampered)), RevocationListFailure.badSignature),
        (await _list(1), RevocationListFailure.rollback),
        (null, RevocationListFailure.missing),
      ]) {
        d.shipped = () async => shipped;
        await d.launch();
        expect(d.failures, [failure]);
        expect(
          d.handle!.revocation.load.snapshot.source,
          RevocationSource.lastGood,
        );
        expectLocked(_id);
        await expectCannotRun(_id, 'revoked');
        await expectUnchanged(before);
      }
    });
  });

  test('a device that never verified a list seeds no bundled plugin when the '
      'shipped list is forged', () async {
    d.bundle(_id, '1.0.0', await _package());
    final empty = await capture();
    final forged = await signRevocationList(
      RevocationList.body(sequence: maxRevocationSequence),
      _pub,
    );
    d.shipped = () async => forged;
    await d.launch();
    expect(d.failures, [RevocationListFailure.unknownSigner]);
    expect(d.handle!.seeding!.problems, isNotEmpty);
    expect(await d.host.installed.all(), isEmpty);
    await expectUnchanged(empty);
  });

  // ===========================================================================
  test('removing a bundled plugin wipes everything the plugin and the host '
      'kept for it; it stays removed after a restart and a restore starts it '
      'with empty data', () async {
    d.shipped = () async => _list(1);
    d.bundle(_id, '1.0.0', await _package());
    await d.launch();
    await storeThroughHost(_id);
    expect(keychainOf(_id), isNotEmpty);
    expect(await PluginStorageService(d.db).keys(_id), ['history']);
    expect((await d.host.logs.stats(_id)).entries, greaterThan(0));

    expect(await d.host.remove(_id), isA<Removed>());
    await expectRemoved(_id);
    expect(keychainOf(_id), isEmpty);
    expect(await d.host.updater.trustStore.pinFor(_id), isNull);
    expect(d.host.state.stateOf(_id), isNull);

    await d.launch();
    expect(d.seeded(_id).status, BundledSeedStatus.removedByUser);
    expect(await d.host.installed.byId(_id), isNull);

    final report = await d.host.restoreBuiltIns();
    expect(report.of(_id)!.status, BundledSeedStatus.installed);
    expectEnabled(_id);
    expect(await PluginStorageService(d.db).keys(_id), isEmpty);
    expect(keychainOf(_id), isEmpty);
    expect((await d.host.logs.stats(_id)).entries, 0);
  });
}
