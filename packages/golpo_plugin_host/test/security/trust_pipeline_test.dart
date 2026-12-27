/// Hostile tests of the whole trust pipeline (task 5.11 of
/// add-plugin-runtime; design D9 "Revocation (v1)", "Pinning and same-id
/// installs", D10, D12 T10 and T12, D14; plugin-management spec,
/// "Revocation", "Updates with permission re-consent", "Removal with data
/// wipe", "App Store-safe mode").
///
/// Everything runs through one real [PluginHost] (the app's composition:
/// installer, update path, trust store, revocation service and enforcer,
/// state service, remover, bundled seeder) over an in-memory database, a
/// scratch install root, an in-memory keychain and the loopback fake
/// release server, restarted over the same data the way the app restarts.
/// Every key is a TEST ONLY key.
///
/// What the neighbouring suites already prove is not repeated here: the
/// list format and loader rules (`test/trust/revocation_list_test.dart`),
/// locks and their persistence (`test/trust/revocation_test.dart`), pin
/// transitions and rotation parsing (`test/trust/trust_store_test.dart`),
/// same-id installs from every source (`same_id_install_test.dart`),
/// hijacked update sources (`link_update_security_test.dart`), the unpacked
/// form (`unpacked_form_test.dart`), the store-build guards
/// (`test/install/safe_mode_test.dart`) and the removal wipe of every table
/// (`test/install/remove_test.dart`). This file attacks the joints between
/// them through the entry points the app uses, and every refusal asserts
/// that nothing changed on disk, in any `plugin_*` table or in the keychain.
///
/// The app's own entry points (the share sheet, a deep link, the Add plugin
/// screen, the update check) live in `app/`; here they are the host API
/// they call: `PluginHost.install` with the source the app builds, and
/// `PluginUpdater.update` for an update check.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/host_world.dart' show NoSignInPresenter;
import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _victim = 'org.example.victim';
const _bystander = 'org.example.bystander';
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
late TestSigningKey _pub;
late TestSigningKey _other;
late TestSigningKey _third;
late FirstPartyKeys _keys;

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

/// One device: database, install root, keychain, the app build's bundled
/// plugins and shipped revocation list, and the running host.
final class _Device {
  _Device._(this.db, this.tmp, this.root, this.server);

  static Future<_Device> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final tmp = Directory.systemTemp.createTempSync('golpo-trust-pipeline-');
    final root = Directory('${tmp.path}/root')..createSync();
    return _Device._(db, tmp, root, await FakeReleaseServer.start());
  }

  final LibraryDatabase db;
  final Directory tmp;
  final Directory root;
  final FakeReleaseServer server;
  final keychain = InMemorySecureKeyValueStore();
  final catalog = <BundledPluginPackage>[];
  final problems = <String>[];

  /// The shipped revocation list loader of the app build.
  Future<List<int>?> Function() shipped = () async => null;

  PluginHost? _host;
  PluginHostReady? handle;

  PluginHost get host => _host!;

  /// The app (re)starts: the running host is disposed and a new one starts
  /// over the same data.
  Future<PluginHostReady> launch({
    bool storeSafe = false,
    ConsentHook? bundledConsent,
  }) async {
    await _host?.dispose();
    final h = _host = PluginHost(
      database: db,
      root: root,
      firstPartyKeys: () async => _keys,
      revocationList: () => shipped(),
      catalog: _Catalog(catalog),
      secureStore: keychain,
      signInPresenter: NoSignInPresenter(),
      appVersion: '1.0.0',
      storeSafe: storeSafe,
      productBuild: false,
      bundledUpdateConsent: bundledConsent,
      onProblem: (message, [error, stack]) => problems.add(message),
    );
    final started = await h.start();
    expect(started, isA<PluginHostReady>(), reason: '$started');
    return handle = started as PluginHostReady;
  }

  List<RevocationListFailure> get failures => handle!.revocation.load.failures;

  Future<void> close() async {
    await _host?.dispose();
    await server.close();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}

/// Everything a refusal must leave alone: every file under the install
/// root, every row of every `plugin_*` table, every keychain item.
typedef _Snapshot = (InstallState, Map<String, String>);

Future<_Snapshot> _capture(_Device d) async =>
    (await InstallState.capture(d.root, d.db), Map.of(d.keychain.items));

Future<void> _expectUnchanged(_Device d, _Snapshot before) async {
  await expectNoResidue(d.root, d.db, before.$1);
  expect(d.keychain.items, before.$2, reason: 'keychain changed');
}

var _serial = 0;

/// A bundle of its own (another hash) on every call.
List<int> _freshBundle() => utf8.encode('$_source// build ${_serial++}\n');

/// The manifest permissions of a package.
final class _Perms {
  const _Perms({
    this.caps = const ['search'],
    this.network = const ['librivox.org'],
    this.signIn,
    this.secureStorage = true,
  });

  final List<String> caps;
  final List<String> network;
  final List<String>? signIn;
  final bool secureStorage;

  Map<String, Object?> get overrides => {
    'capabilities': caps,
    'permissions': {
      'network': network,
      'signIn': ?signIn,
      'secureStorage': secureStorage,
    },
  };
}

/// The files of a package of [id] at [version] signed by [by] (unsigned
/// when null), with [bundle] or a fresh one.
Future<List<ZipEntry>> _entries(
  String id, {
  String version = '1.0.0',
  TestSigningKey? by,
  _Perms perms = const _Perms(),
  List<int>? bundle,
  Map<String, Object?> extra = const {},
}) => signedPackageEntries(
  by,
  withIcon: false,
  bundle: bundle ?? _freshBundle(),
  overrides: {
    'id': id,
    'apiVersion': '1.0',
    'version': version,
    ...perms.overrides,
    ...extra,
  },
);

Future<Uint8List> _package(
  String id, {
  String version = '1.0.0',
  TestSigningKey? by,
  _Perms perms = const _Perms(),
  List<int>? bundle,
  Map<String, Object?> extra = const {},
}) async => buildZip(
  await _entries(
    id,
    version: version,
    by: by,
    perms: perms,
    bundle: bundle,
    extra: extra,
  ),
);

/// A revocation list file signed by [by] (default: the first-party key).
Future<Uint8List> _list(
  int sequence, {
  List<Map<String, Object?>> packages = const [],
  List<Map<String, Object?>> keys = const [],
  List<Map<String, Object?>> plugins = const [],
  TestSigningKey? by,
  String? keyId,
}) => signRevocationList(
  RevocationList.body(
    sequence: sequence,
    packages: packages,
    keys: keys,
    plugins: plugins,
  ),
  by ?? _fp,
  keyId: keyId,
);

Map<String, Object?> _revokeBundle(String sha) => {
  'bundleSha256': sha,
  'reason': _reason,
};

Map<String, Object?> _revokeKey(String keyId) => {
  'keyId': keyId,
  'reason': _reason,
};

Map<String, Object?> _revokePlugin(String id, [List<String>? versions]) => {
  'pluginId': id,
  'versions': ?versions,
  'reason': _reason,
};

/// [file] with its JSON changed by [change] (the signature is kept).
Uint8List _edit(List<int> file, void Function(Map<String, Object?>) change) {
  final json = jsonDecode(utf8.decode(file)) as Map<String, Object?>;
  change(json);
  return utf8.encode(jsonEncode(json));
}

/// A rotation statement file for [pluginId] from [from] to [to], signed by
/// [signedBy].
Future<Uint8List> _rotation({
  required String pluginId,
  required TestSigningKey from,
  required TestSigningKey to,
  required TestSigningKey signedBy,
  int sequence = 1,
  DateTime? notAfter,
}) async {
  final body = RotationStatement.body(
    pluginId: pluginId,
    fromKeyId: from.keyId,
    toKeyId: to.keyId,
    sequence: sequence,
    notAfter: notAfter,
  );
  return RotationStatement.encode(
    body,
    await signedBy.signBytes(RotationStatement.messageToSign(body)),
  );
}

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

Matcher _refusedBy<T extends PinRefused>() =>
    isA<PublisherRefused>().having((o) => o.decision, 'decision', isA<T>());

Matcher _rotationFailed(RotationFailure failure) =>
    isA<PublisherRefused>().having(
      (o) => o.decision,
      'decision',
      isA<DifferentPublisher>().having(
        (p) => p.rotationFailure,
        'rotationFailure',
        failure,
      ),
    );

void main() {
  late _Device d;

  setUpAll(() async {
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _other = await TestSigningKey.fromLabel(unknownLabel);
    _third = await TestSigningKey.fromLabel(
      'TEST ONLY golpo trust pipeline third publisher key',
    );
    _keys = FirstPartyKeys.of([_fp.key], productBuild: false);
  });

  setUp(() async {
    d = await _Device.create();
    addTearDown(d.close);
  });

  /// Installs [bytes] (or a fresh package of [id]) from a file, accepting
  /// the consent.
  Future<InstalledPlugin> install(
    String id, {
    String version = '1.0.0',
    TestSigningKey? by,
    _Perms perms = const _Perms(),
    List<int>? bundle,
  }) async {
    final outcome = await d.host.install(
      PackageBytesSource(
        await _package(
          id,
          version: version,
          by: by,
          perms: perms,
          bundle: bundle,
        ),
        name: '$id.golpo',
      ),
      consent: _Consents().call,
    );
    expect(outcome, isA<Installed>(), reason: '$outcome');
    return (outcome as Installed).plugin;
  }

  /// Runs [id] once so it stores through the host (key-value storage,
  /// secure storage, log), and flushes the log.
  Future<void> storeThroughHost(String id) async {
    final result = await d.host.gateway.search(
      id,
      const PluginSearchQuery(text: 'store'),
    );
    expect(result, isA<GatewaySuccess<PluginSearchPage>>(), reason: '$result');
    await d.host.logs.flush();
  }

  void expectLocked(String id) {
    final state = d.host.state.stateOf(id);
    expect(state, isA<PluginLocked>(), reason: '$id: $state');
    expect((state! as PluginLocked).message, 'Disabled by Golpo: $_reason');
    expect(d.host.scheduler.pluginIds, isNot(contains(id)));
    expect(d.host.gateway.plugins.plugin(id)!.enabled, isFalse);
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
    expect(result, isA<GatewayFailure<PluginSearchPage>>());
    final error = (result as GatewayFailure<PluginSearchPage>).error;
    expect(error.code, GatewayErrorCode.disabled);
    expect(error.reason, reason);
  }

  // ===========================================================================
  group('a tampered, rolled back, replaced or withheld revocation list', () {
    late Uint8List inForce;
    late _Snapshot before;

    setUp(() async {
      d.shipped = () async => _list(1);
      await d.launch();
      final victim = await install(_victim, by: _pub);
      await install(_bystander, by: _pub);
      // The next app release revokes the victim's package.
      inForce = await _list(2, packages: [_revokeBundle(victim.bundleSha256)]);
      d.shipped = () async => inForce;
      await d.launch();
      expect(d.failures, isEmpty);
      expectLocked(_victim);
      expectEnabled(_bystander);
      before = await _capture(d);
    });

    /// An app start with [shipped] keeps the list in force, reports
    /// [failures], keeps the victim locked and writes nothing.
    Future<void> expectKept(
      Future<List<int>?> Function() shipped,
      List<RevocationListFailure> failures,
    ) async {
      d.shipped = shipped;
      await d.launch();
      expect(d.failures, failures);
      final snapshot = d.handle!.revocation.load.snapshot;
      expect(snapshot.source, RevocationSource.lastGood);
      expect(snapshot.list!.sequence, 2);
      expectLocked(_victim);
      await expectCannotRun(_victim, 'revoked');
      expectEnabled(_bystander);
      await _expectUnchanged(d, before);
    }

    test('its signature broken', () async {
      await expectKept(
        () async => _edit(inForce, (json) {
          final sig = json['sig']! as String;
          json['sig'] = '${sig[0] == 'A' ? 'B' : 'A'}${sig.substring(1)}';
        }),
        [RevocationListFailure.badSignature],
      );
    });

    test('the entry removed, the signature kept', () async {
      await expectKept(
        () async => _edit(inForce, (json) {
          (json['list']! as Map<String, Object?>)['packages'] = <Object?>[];
        }),
        [RevocationListFailure.badSignature],
      );
    });

    test(
      'the entry removed and the sequence raised, the signature kept',
      () async {
        await expectKept(
          () async => _edit(inForce, (json) {
            final list = json['list']! as Map<String, Object?>;
            list['packages'] = <Object?>[];
            list['sequence'] = 99;
          }),
          [RevocationListFailure.badSignature],
        );
      },
    );

    test('re-signed without the entry by a key Golpo does not ship', () async {
      await expectKept(() async => _list(3, by: _other), [
        RevocationListFailure.unknownSigner,
      ]);
    });

    test('re-signed without the entry by another key under the first-party '
        'key id', () async {
      await expectKept(() async => _list(3, by: _other, keyId: _fp.keyId), [
        RevocationListFailure.badSignature,
      ]);
    });

    test('rolled back to the older, genuinely signed list', () async {
      await expectKept(() async => _list(1), [RevocationListFailure.rollback]);
    });

    test(
      'replaced by an empty, genuinely signed list with the same sequence',
      () async {
        await expectKept(() async => _list(2), [
          RevocationListFailure.sequenceReused,
        ]);
      },
    );

    test('replaced by an empty list with the highest sequence, signed by an '
        'attacker', () async {
      await expectKept(() async => _list(maxRevocationSequence, by: _other), [
        RevocationListFailure.unknownSigner,
      ]);
    });

    test('replaced by something that is not a list', () async {
      await expectKept(() async => utf8.encode('{}'), [
        RevocationListFailure.malformed,
      ]);
    });

    test('withheld: the asset is missing', () async {
      await expectKept(() async => null, [RevocationListFailure.missing]);
    });

    test('withheld: the asset cannot be read', () async {
      await expectKept(
        () async => throw const FileSystemException('withheld'),
        [RevocationListFailure.missing],
      );
      expect(d.problems, contains(startsWith('The shipped revocation list')));
    });

    test('withheld while the stored list is damaged: no list verifies, so '
        'nothing runs, nothing installs and nothing is persisted', () async {
      await d.db.customStatement(
        "UPDATE plugin_revocation_state SET list_bytes = X'7b7d'",
      );
      final damaged = await _capture(d);
      d.shipped = () async => null;
      await d.launch();
      expect(d.failures, [
        RevocationListFailure.missing,
        RevocationListFailure.storedStateCorrupt,
      ]);
      expect(d.handle!.revocation.load.snapshot.isAvailable, isFalse);
      // The victim keeps its stored lock; the bystander is blocked too, as
      // unverified rather than revoked.
      expectLocked(_victim);
      expect(
        d.host.state.stateOf(_bystander),
        isA<PluginRevocationUnverified>(),
      );
      expect(d.host.scheduler.pluginIds, isEmpty);
      await expectCannotRun(_bystander, 'revocation-unverified');
      final asked = _Consents();
      expect(
        await d.host.install(
          PackageBytesSource(await _package('org.example.new', by: _pub)),
          consent: asked.call,
        ),
        isA<PackageRevoked>(),
      );
      expect(asked.requests, isEmpty);
      await _expectUnchanged(d, damaged);

      // A release whose list verifies lifts the unverified state; the lock
      // still holds.
      d.shipped = () async => _list(3);
      await d.launch();
      expectLocked(_victim);
      expectEnabled(_bystander);
    });
  });

  group('a device that never verified a list', () {
    test(
      'a forged empty list blocks every plugin, bundled ones included',
      () async {
        final bundled = await _package('org.golpo.builtin', by: _fp);
        d.catalog.add(
          BundledPluginPackage(
            id: 'org.golpo.builtin',
            version: '1.0.0',
            open: () => Stream.value(bundled),
          ),
        );
        final empty = await _capture(d);
        d.shipped = () async => _list(maxRevocationSequence, by: _other);
        await d.launch();
        expect(d.failures, [RevocationListFailure.unknownSigner]);
        expect(d.handle!.seeding!.problems, isNotEmpty);
        expect(await d.host.installed.all(), isEmpty);
        final asked = _Consents();
        expect(
          await d.host.install(
            PackageBytesSource(await _package(_victim, by: _pub)),
            consent: asked.call,
          ),
          isA<PackageRevoked>(),
        );
        expect(asked.requests, isEmpty);
        await _expectUnchanged(d, empty);
      },
    );
  });

  // ===========================================================================
  group('a revoked plugin', () {
    late List<int> bundle;
    late InstalledPlugin victim;

    setUp(() async {
      d.shipped = () async => _list(1);
      await d.launch();
      bundle = _freshBundle();
      victim = await install(_victim, by: _pub, bundle: bundle);
      await storeThroughHost(_victim);
    });

    /// The next app release ships a list with these entries.
    Future<void> revoke({
      List<Map<String, Object?>> packages = const [],
      List<Map<String, Object?>> keys = const [],
      List<Map<String, Object?>> plugins = const [],
    }) async {
      final next = await _list(
        2,
        packages: packages,
        keys: keys,
        plugins: plugins,
      );
      d.shipped = () async => next;
      await d.launch();
      expect(d.failures, isEmpty);
    }

    /// Offers [bytes] as a same-id install and through an update check;
    /// both must be refused with [matcher], ask nothing and change nothing.
    Future<void> expectUpdateRefused(List<int> bytes, Matcher matcher) async {
      final before = await _capture(d);
      final asked = _Consents();
      expect(
        await d.host.install(PackageBytesSource(bytes), consent: asked.call),
        matcher,
        reason: 'same-id install',
      );
      final url = 'https://$fakeAssetHost/victim/${_serial++}/latest.golpo';
      d.server.serve(url, bytes);
      final checked = await d.host.updater.update(
        _victim,
        UrlPackageSource(url, fetcher: d.server.fetcher()),
        consent: asked.call,
        trigger: UpdateTrigger.updateCheck,
      );
      expect(checked, isA<InstallRefused>(), reason: 'update check');
      expect(checked, isNot(isA<Updated>()));
      expect(asked.requests, isEmpty);
      await _expectUnchanged(d, before);
    }

    /// Removes the victim (allowed while it is locked), then offers [bytes]
    /// as a fresh install: refused with [matcher], nothing asked, nothing
    /// written.
    Future<void> expectReinstallRefused(
      List<int> bytes,
      Matcher matcher,
    ) async {
      expect(await d.host.remove(_victim), isA<Removed>());
      await expectNoTraceOf(d.root, d.db, _victim);
      final before = await _capture(d);
      final asked = _Consents();
      expect(
        await d.host.install(PackageBytesSource(bytes), consent: asked.call),
        matcher,
      );
      expect(asked.requests, isEmpty);
      await _expectUnchanged(d, before);
      await expectNoTraceOf(d.root, d.db, _victim);
    }

    test(
      'by its package hash: does not run, cannot be switched on, and its '
      'bundle cannot come back under a new version, manifest or key',
      () async {
        await revoke(packages: [_revokeBundle(victim.bundleSha256)]);
        expectLocked(_victim);
        await expectCannotRun(_victim, 'revoked');
        expect(await d.host.state.enable(_victim), isA<EnableRefused>());
        await expectUpdateRefused(
          await _package(_victim, version: '2.0.0', by: _pub, bundle: bundle),
          isA<PackageRevoked>(),
        );
        await expectReinstallRefused(
          await _package(_victim, version: '3.0.0', by: _other, bundle: bundle),
          isA<PackageRevoked>(),
        );
      },
    );

    test('by its signing key: nothing that key signs updates or reinstalls '
        'it', () async {
      await revoke(keys: [_revokeKey(_pub.keyId)]);
      expectLocked(_victim);
      await expectUpdateRefused(
        await _package(_victim, version: '2.0.0', by: _pub),
        _refusedBy<RevokedPublisher>(),
      );
      await expectReinstallRefused(
        await _package(_victim, version: '3.0.0', by: _pub),
        _refusedBy<RevokedPublisher>(),
      );
    });

    test('by its plugin id: a rebuilt bundle under a new version neither '
        'updates nor reinstalls it', () async {
      await revoke(plugins: [_revokePlugin(_victim)]);
      expectLocked(_victim);
      await expectUpdateRefused(
        await _package(_victim, version: '2.0.0', by: _pub),
        isA<PackageRevoked>(),
      );
      await expectReinstallRefused(
        await _package(_victim, version: '3.0.0', by: _other),
        isA<PackageRevoked>(),
      );
    });

    test('by its plugin id, unsigned: a reinstall without a signature is '
        'refused too', () async {
      await revoke(plugins: [_revokePlugin(_victim)]);
      await expectReinstallRefused(
        await _package(_victim, version: '3.0.0'),
        isA<PackageRevoked>(),
      );
    });

    test('by one version: an update to that version is refused while the '
        'running version keeps running; a later version is accepted', () async {
      await revoke(
        plugins: [
          _revokePlugin(_victim, ['1.1.0']),
        ],
      );
      expectEnabled(_victim);
      await expectUpdateRefused(
        await _package(_victim, version: '1.1.0', by: _pub),
        isA<PackageRevoked>(),
      );
      await expectUpdateRefused(
        await _package(_victim, version: '1.1.0+rebuilt', by: _pub),
        isA<PackageRevoked>(),
      );
      expectEnabled(_victim);
      final later = await d.host.install(
        PackageBytesSource(await _package(_victim, version: '1.2.0', by: _pub)),
        consent: _Consents().call,
      );
      expect(later, isA<Updated>());
      expectEnabled(_victim);
    });
  });

  // ===========================================================================
  group('rotation statements', () {
    late _Snapshot before;

    setUp(() async {
      d.shipped = () async => _list(1);
      await d.launch();
      await install(_victim, by: _pub);
      await install(_bystander, by: _pub);
      await storeThroughHost(_victim);
      before = await _capture(d);
    });

    /// A same-id install of [_victim] at [version] signed by [by], carrying
    /// [statements].
    Future<InstallOutcome> offer(
      String version,
      TestSigningKey by,
      List<Uint8List> statements, {
      _Consents? consent,
    }) async => d.host.install(
      WithRotationStatements(
        PackageBytesSource(await _package(_victim, version: version, by: by)),
        statements,
      ),
      consent: (consent ?? _Consents()).call,
    );

    Future<void> expectRefused(
      String version,
      TestSigningKey by,
      List<Uint8List> statements,
      Matcher matcher,
    ) async {
      final snapshot = await _capture(d);
      final asked = _Consents();
      expect(await offer(version, by, statements, consent: asked), matcher);
      expect(asked.requests, isEmpty);
      await _expectUnchanged(d, snapshot);
    }

    test('forged: signed by the new key itself', () async {
      await expectRefused('2.0.0', _other, [
        await _rotation(
          pluginId: _victim,
          from: _pub,
          to: _other,
          signedBy: _other,
        ),
      ], _rotationFailed(RotationFailure.badSignature));
      await _expectUnchanged(d, before);
    });

    test('forged: a genuine signature moved onto another new key', () async {
      final genuine = jsonDecode(
        utf8.decode(
          await _rotation(
            pluginId: _victim,
            from: _pub,
            to: _other,
            signedBy: _pub,
          ),
        ),
      ) as Map<String, Object?>;
      final moved = RotationStatement.encode(
        RotationStatement.body(
          pluginId: _victim,
          fromKeyId: _pub.keyId,
          toKeyId: _third.keyId,
          sequence: 1,
        ),
        decodeBase64UrlUnpadded(genuine['sig']! as String, 64)!,
      );
      await expectRefused('2.0.0', _third, [
        moved,
      ], _rotationFailed(RotationFailure.badSignature));
    });

    test('expired', () async {
      await expectRefused('2.0.0', _other, [
        await _rotation(
          pluginId: _victim,
          from: _pub,
          to: _other,
          signedBy: _pub,
          notAfter: DateTime.utc(2001),
        ),
      ], _rotationFailed(RotationFailure.expired));
    });

    test('for another plugin of the same publisher', () async {
      await expectRefused('2.0.0', _other, [
        await _rotation(
          pluginId: _bystander,
          from: _pub,
          to: _other,
          signedBy: _pub,
        ),
      ], _rotationFailed(RotationFailure.wrongPlugin));
      await _expectUnchanged(d, before);
    });

    test('to a key the revocation list revokes', () async {
      final next = await _list(2, keys: [_revokeKey(_other.keyId)]);
      d.shipped = () async => next;
      await d.launch();
      expectEnabled(_victim);
      await expectRefused('2.0.0', _other, [
        await _rotation(
          pluginId: _victim,
          from: _pub,
          to: _other,
          signedBy: _pub,
        ),
      ], isA<PublisherRefused>());
      expectEnabled(_victim);
    });

    test(
      'replayed after the pin moved on: a retired key never returns',
      () async {
        final first = await _rotation(
          pluginId: _victim,
          from: _pub,
          to: _other,
          signedBy: _pub,
        );
        final second = await _rotation(
          pluginId: _victim,
          from: _other,
          to: _third,
          signedBy: _other,
          sequence: 2,
        );
        expect(await offer('1.1.0', _other, [first]), isA<Updated>());
        expect(await offer('1.2.0', _third, [second]), isA<Updated>());
        final pin = (await d.host.updater.trustStore.pinFor(_victim))!;
        expect(pin.key!.keyId, _third.keyId);
        expect(pin.sequence, 2);

        // Whoever holds a retired key (perhaps leaked) tries every replay.
        await expectRefused('9.0.0', _other, [first], isA<PublisherRefused>());
        await expectRefused('9.0.0', _other, [
          first,
          second,
        ], isA<PublisherRefused>());
        await expectRefused('9.0.0', _pub, const [], isA<PublisherRefused>());
        await expectRefused('9.0.0', _pub, [
          await _rotation(
            pluginId: _victim,
            from: _other,
            to: _pub,
            signedBy: _other,
            sequence: 3,
          ),
        ], isA<PublisherRefused>());
        // The data survived both genuine rotations.
        expect(
          await PluginStorageService(d.db).get(_victim, 'history'),
          'seen',
        );
      },
    );
  });

  // ===========================================================================
  group('silent permission escalation', () {
    // (name, before, after, what the permission screen must list)
    final cases = <(String, _Perms, _Perms, void Function(PermissionDiff))>[
      (
        'a new network domain hidden by reordering and letter case',
        const _Perms(network: ['librivox.org', 'api.example.com']),
        const _Perms(
          network: ['Api.Example.COM', 'Analytics.Example.com', 'LIBRIVOX.org'],
        ),
        (diff) {
          expect(diff.addedNetworkDomains, ['analytics.example.com']);
          expect(diff.removedNetworkDomains, isEmpty);
        },
      ),
      (
        'an exact host widened to a wildcard among reordered domains',
        const _Perms(network: ['librivox.org', 'api.example.com']),
        const _Perms(network: ['*.Example.com', 'librivox.org']),
        (diff) => expect(diff.addedNetworkDomains, ['*.example.com']),
      ),
      (
        'a new sign-in domain next to a re-spelled one',
        const _Perms(
          caps: ['account', 'search'],
          network: ['*.example.com'],
          signIn: ['login.example.com'],
        ),
        const _Perms(
          caps: ['search', 'account'],
          network: ['*.example.com'],
          signIn: ['sso.example.com', 'LOGIN.example.com'],
        ),
        (diff) {
          expect(diff.addedSignInDomains, ['sso.example.com']);
          expect(diff.removedSignInDomains, isEmpty);
          expect(diff.addedNetworkDomains, isEmpty);
        },
      ),
      (
        'a new capability among reordered ones',
        const _Perms(caps: ['search', 'source']),
        const _Perms(caps: ['source', 'metadata', 'search']),
        (diff) => expect(diff.addedCapabilities, [PluginCapability.metadata]),
      ),
      (
        'secure storage',
        const _Perms(secureStorage: false),
        const _Perms(),
        (diff) => expect(diff.secureStorageGained, isTrue),
      ),
    ];

    for (final route in _Route.values) {
      group('through ${route.name}', () {
        late TestSigningKey signer;

        setUp(() {
          signer = route == _Route.bundled ? _fp : _pub;
          d.shipped = () async => _list(1);
        });

        /// Installs [_victim] 1.0.0 with [perms] the way [route] expects it
        /// installed.
        Future<void> installBase(_Perms perms) async {
          if (route == _Route.bundled) {
            d.catalog.add(await _bundled('1.0.0', signer, perms));
            await d.launch();
            expect(
              d.handle!.seeding!.of(_victim)!.status,
              BundledSeedStatus.installed,
            );
          } else {
            await d.launch();
            await install(_victim, by: signer, perms: perms);
          }
          expectEnabled(_victim);
        }

        /// Delivers [_victim] 1.1.0 with [perms] through [route].
        Future<InstallOutcome?> deliver(_Perms perms, _Consents consent) async {
          switch (route) {
            case _Route.file:
              return d.host.install(
                PackageBytesSource(
                  await _package(
                    _victim,
                    version: '1.1.0',
                    by: signer,
                    perms: perms,
                  ),
                ),
                consent: consent.call,
              );
            case _Route.packageLink:
              final url = 'https://$fakeAssetHost/l/${_serial++}/p.golpo';
              d.server.serve(
                url,
                await _package(
                  _victim,
                  version: '1.1.0',
                  by: signer,
                  perms: perms,
                ),
              );
              return d.host.install(
                UrlPackageSource(url, fetcher: d.server.fetcher()),
                consent: consent.call,
              );
            case _Route.manifestLink:
              final dir = 'https://$fakeAssetHost/m/${_serial++}/';
              for (final entry in await _entries(
                _victim,
                version: '1.1.0',
                by: signer,
                perms: perms,
              )) {
                d.server.serve('$dir${entry.name}', entry.data);
              }
              return d.host.install(
                ManifestLinkSource(
                  '${dir}manifest.json',
                  fetcher: d.server.fetcher(),
                ),
                consent: consent.call,
              );
            case _Route.updateCheck:
              final url = 'https://$fakeAssetHost/u/${_serial++}/p.golpo';
              d.server.serve(
                url,
                await _package(
                  _victim,
                  version: '1.1.0',
                  by: signer,
                  perms: perms,
                ),
              );
              return d.host.updater.update(
                _victim,
                UrlPackageSource(url, fetcher: d.server.fetcher()),
                consent: consent.call,
                trigger: UpdateTrigger.updateCheck,
              );
            case _Route.bundled:
              d.catalog
                ..clear()
                ..add(await _bundled('1.1.0', signer, perms));
              await d.launch(bundledConsent: consent.call);
              return d.handle!.seeding!.of(_victim)?.outcome;
          }
        }

        for (final (name, before, after, check) in cases) {
          test('$name needs the permission screen; declining it changes '
              'nothing', () async {
            await installBase(before);
            final snapshot = await _capture(d);
            final consent = _Consents(ConsentDecision.decline);
            final outcome = await deliver(after, consent);
            expect(outcome, isA<InstallCancelled>(), reason: '$outcome');
            final update = consent.requests.single.update;
            expect(update, isNotNull, reason: 'shown as an update');
            expect(update!.installedVersion, '1.0.0');
            expect(update.diff.requiresConsent, isTrue);
            check(update.diff);
            await _expectUnchanged(d, snapshot);
            expect((await d.host.installed.byId(_victim))!.version, '1.0.0');
            expectEnabled(_victim);
          });
        }

        test('a re-spelled, reordered list is no change', () async {
          await installBase(
            const _Perms(network: ['librivox.org', 'api.example.com']),
          );
          final consent = _Consents();
          final outcome = await deliver(
            const _Perms(network: ['API.example.com', 'LibriVox.ORG']),
            consent,
          );
          expect(outcome, isA<Updated>(), reason: '$outcome');
          final diff = (outcome! as Updated).diff;
          expect(diff.hasAdditions, isFalse);
          expect(diff.hasRemovals, isFalse);
          if (route == _Route.updateCheck || route == _Route.bundled) {
            expect(consent.requests, isEmpty, reason: 'nothing to approve');
          }
        });
      });
    }

    test('a capability spelled in another letter case is refused, not read '
        'as the capability', () async {
      d.shipped = () async => _list(1);
      await d.launch();
      await install(_victim, by: _pub);
      final snapshot = await _capture(d);
      final consent = _Consents();
      final outcome = await d.host.install(
        PackageBytesSource(
          await _package(
            _victim,
            version: '1.1.0',
            by: _pub,
            perms: const _Perms(caps: ['search', 'Metadata']),
          ),
        ),
        consent: consent.call,
      );
      expect(outcome, isA<PackageInvalid>());
      expect(consent.requests, isEmpty);
      await _expectUnchanged(d, snapshot);
    });

    test('a storage quota claimed in the manifest grants nothing: the format '
        'has no such permission and the quota is the host\'s own', () async {
      // Decided by the design (D17): every quota is a constant of the host,
      // never a manifest field, so there is no quota an update could raise.
      // Unknown members are carried as data and never read as permissions.
      d.shipped = () async => _list(1);
      await d.launch();
      await install(_victim, by: _pub);
      final consent = _Consents();
      final outcome = await d.host.install(
        PackageBytesSource(
          await _package(
            _victim,
            version: '1.1.0',
            by: _pub,
            extra: {
              'storageQuota': 1 << 30,
              'permissions': {
                'network': ['librivox.org'],
                'secureStorage': true,
                'storageQuota': 1 << 30,
              },
            },
          ),
        ),
        consent: consent.call,
      );
      expect(outcome, isA<Updated>(), reason: '$outcome');
      final update = consent.requests.single.update!;
      expect(update.diff.hasAdditions, isFalse);
      final record = (await d.host.installed.byId(_victim))!;
      expect(
        record.manifest.permissions.toJson().keys,
        isNot(contains('storageQuota')),
      );
    });
  });

  // ===========================================================================
  group('removal', () {
    test('wipes everything the plugin and the host kept for it; a reinstall, '
        'even by another publisher, sees none of it', () async {
      d.shipped = () async => _list(1);
      await d.launch();
      await install(_victim, by: _pub);
      await install(_bystander, by: _pub);
      await storeThroughHost(_victim);
      await storeThroughHost(_bystander);
      await UpdateCheckStore(d.db)
          .save(_victim, checkedAt: DateTime.utc(2026, 12), etag: '"v1"');
      // A lock the list wrote, then a removal while the plugin is locked.
      final next = await _list(
        2,
        plugins: [
          _revokePlugin(_victim, ['1.0.0']),
        ],
      );
      d.shipped = () async => next;
      await d.launch();
      expectLocked(_victim);
      // Everything below was really written, so its absence later means it
      // was wiped.
      expect(
        d.keychain.items.keys.where((k) => k.contains(_victim)),
        isNotEmpty,
      );
      expect(await PluginStorageService(d.db).keys(_victim), ['history']);
      expect((await d.host.logs.stats(_victim)).entries, greaterThan(0));
      expect(await UpdateCheckStore(d.db).read(_victim), isNotNull);
      expect(await d.host.updater.trustStore.pinFor(_victim), isNotNull);
      final bystander = (await _capture(d)).$1;

      expect(await d.host.remove(_victim), isA<Removed>());

      await expectNoTraceOf(d.root, d.db, _victim);
      expect(d.keychain.items.keys.where((k) => k.contains(_victim)), isEmpty);
      expect(await d.host.updater.trustStore.pinFor(_victim), isNull);
      expect(d.host.state.stateOf(_victim), isNull);
      expect(await d.host.remover.isPending(_victim), isFalse);
      // The neighbour lost nothing.
      final after = (await _capture(d)).$1;
      for (final table in bystander.rows.keys) {
        expect(
          after.rows[table]!.where((r) => r.contains(_bystander)),
          bystander.rows[table]!.where((r) => r.contains(_bystander)),
          reason: table,
        );
      }

      // A reinstall is a fresh install with a fresh consent, by any key.
      final consent = _Consents();
      final again = await d.host.install(
        PackageBytesSource(
          await _package(_victim, version: '1.0.1', by: _other),
        ),
        consent: consent.call,
      );
      expect(again, isA<Installed>(), reason: '$again');
      expect(consent.requests.single.update, isNull);
      expectEnabled(_victim);
      expect(await PluginStorageService(d.db).keys(_victim), isEmpty);
      expect(d.keychain.items.keys.where((k) => k.contains(_victim)), isEmpty);
      expect((await d.host.logs.stats(_victim)).entries, 0);
      expect(await UpdateCheckStore(d.db).read(_victim), isNull);
      final pin = (await d.host.updater.trustStore.pinFor(_victim))!;
      expect(pin.key!.keyId, _other.keyId);
      expect(pin.revision, 1);
    });
  });

  // ===========================================================================
  group('App Store-safe mode', () {
    const builtin = 'org.golpo.builtin';
    late _Snapshot before;

    setUp(() async {
      final bytes = await _package(builtin, by: _fp);
      d.catalog.add(
        BundledPluginPackage(
          id: builtin,
          version: '1.0.0',
          open: () => Stream.value(bytes),
        ),
      );
      d.shipped = () async => _list(1);
      await d.launch(storeSafe: true);
      expectEnabled(builtin);
      before = await _capture(d);
    });

    Future<void> expectDeclined(InstallSource source, String message) async {
      final requests = d.server.requests.length;
      final consent = _Consents();
      final outcome = await d.host.install(source, consent: consent.call);
      expect(outcome, isA<SourceNotAllowed>(), reason: '$outcome');
      expect((outcome as SourceNotAllowed).userMessage, message);
      expect(consent.requests, isEmpty);
      expect(d.server.requests, hasLength(requests), reason: 'no request');
      await _expectUnchanged(d, before);
    }

    test('a shared package file is declined even when Golpo signed it, even '
        'as a newer version of the built-in plugin, even with rotation '
        'statements', () async {
      await expectDeclined(
        PackageBytesSource(await _package('org.example.shared', by: _fp)),
        fileInstallUnavailableMessage,
      );
      await expectDeclined(
        PackageBytesSource(
          await _package(builtin, version: '9.0.0', by: _fp),
          name: 'builtin.golpo',
        ),
        fileInstallUnavailableMessage,
      );
      await expectDeclined(
        WithRotationStatements(
          PackageBytesSource(await _package(builtin, version: '9.0.0')),
          [
            await _rotation(
              pluginId: builtin,
              from: _fp,
              to: _other,
              signedBy: _fp,
            ),
          ],
        ),
        fileInstallUnavailableMessage,
      );
    });

    test('a shared manifest file is declined', () async {
      final entries = await _entries('org.example.shared', by: _fp);
      await expectDeclined(
        ManifestFileSource.bytes(
          manifest: entries.firstWhere((e) => e.name == 'manifest.json').data,
          bundle: entries.firstWhere((e) => e.name == 'plugin.js').data,
          signature: entries.firstWhere((e) => e.name == 'signature').data,
        ),
        fileInstallUnavailableMessage,
      );
    });

    test('a deep link to a package, a manifest or a repository release is '
        'declined without a request', () async {
      const package = 'https://$fakeAssetHost/deep/p.golpo';
      const manifest = 'https://$fakeAssetHost/deep/manifest.json';
      d.server.serve(package, await _package('org.example.deep', by: _fp));
      for (final e in await _entries('org.example.deep', by: _fp)) {
        d.server.serve('https://$fakeAssetHost/deep/${e.name}', e.data);
      }
      final fetcher = d.server.fetcher();
      await expectDeclined(
        UrlPackageSource(package, fetcher: fetcher),
        linkInstallUnavailableMessage,
      );
      await expectDeclined(
        ManifestLinkSource(manifest, fetcher: fetcher),
        linkInstallUnavailableMessage,
      );
      final release = RepositoryRelease(
        address: RepositoryAddress.tryParse('https://github.com/acme/deep')!,
        tag: 'v1.0.0',
        assets: const [ReleaseAsset(name: 'p.golpo', url: package)],
      );
      await expectDeclined(
        release.source(release.assets.single, fetcher),
        linkInstallUnavailableMessage,
      );
    });

    test('a stored update source is never used', () async {
      // The same data as an open build left it: a plugin installed from a
      // package link, which a store build must neither update from its
      // link nor let a bundled entry replace with unverified code.
      await d.launch();
      const link = 'https://$fakeAssetHost/stored/p.golpo';
      d.server.serve(link, await _package(_victim, by: _pub));
      final installed = await d.host.install(
        UrlPackageSource(link, fetcher: d.server.fetcher()),
        consent: _Consents().call,
      );
      expect(installed, isA<Installed>());
      expect((installed as Installed).plugin.sourceKind, InstallSourceKind.url);
      final newer = await _package(_victim, version: '2.0.0', by: _pub);
      d.server.serve(link, newer);
      d.catalog.add(
        BundledPluginPackage(
          id: _victim,
          version: '2.0.0',
          open: () => Stream.value(newer),
        ),
      );
      final consent = _Consents();
      await d.launch(storeSafe: true, bundledConsent: consent.call);
      expect(d.handle!.seeding!.of(_victim)!.outcome, isA<TrustNotAllowed>());
      final snapshot = await _capture(d);
      final requests = d.server.requests.length;
      final outcome = await d.host.updater.update(
        _victim,
        UrlPackageSource(link, fetcher: d.server.fetcher()),
        consent: consent.call,
        trigger: UpdateTrigger.updateCheck,
      );
      expect(outcome, isA<SourceNotAllowed>());
      expect(consent.requests, isEmpty);
      expect(d.server.requests, hasLength(requests));
      await _expectUnchanged(d, snapshot);
      expect((await d.host.installed.byId(_victim))!.version, '1.0.0');
    });
  });
}

/// The update routes a package of an installed id can take.
enum _Route {
  /// A package file shared to the app (a same-id install).
  file,

  /// A package link entered or opened (a same-id install).
  packageLink,

  /// A manifest link (a same-id install of the unpacked form).
  manifestLink,

  /// Update after an update check of a link-installed plugin.
  updateCheck,

  /// A newer bundled version after an app update.
  bundled,
}

/// A bundled catalog entry of [_victim] at [version].
Future<BundledPluginPackage> _bundled(
  String version,
  TestSigningKey signer,
  _Perms perms,
) async {
  final bytes = await _package(
    _victim,
    version: version,
    by: signer,
    perms: perms,
  );
  return BundledPluginPackage(
    id: _victim,
    version: version,
    open: () => Stream.value(bytes),
  );
}
