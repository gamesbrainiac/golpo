// Tests for the installer pipeline (task 5.4 of add-plugin-runtime).
//
// Every key here is a TEST ONLY key (tools/plugin-fixtures labels).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/install_residue.dart';
import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

/// Runs migration steps on a plain database.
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

Future<LibraryDatabase> _openDb([File? file]) async {
  final db = LibraryDatabase(
    file == null ? NativeDatabase.memory() : NativeDatabase(file),
  );
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  return db;
}

/// The default fixture manifest id (`PluginPackageFixture.valid()`).
const _id = 'org.librivox.catalog';

late TestSigningKey _fp; // TEST ONLY first-party key
late TestSigningKey _pub; // TEST ONLY publisher key
late TestSigningKey _other; // TEST ONLY unknown key
late FirstPartyKeys _firstParty;
late FixtureSet _fixtures;

Future<ConsentDecision> _accept(ConsentRequest _) async =>
    ConsentDecision.accept;

Future<ConsentDecision> _mustNotAsk(ConsentRequest r) async =>
    fail('consent must not be asked for $r');

/// A package built from the fixture manifest with [overrides], signed by
/// [signer] (unsigned when null).
Future<Uint8List> _package(
  TestSigningKey? signer, {
  Map<String, Object?> overrides = const {},
  bool withIcon = true,
  List<int>? bundle,
}) async => buildZip(
  await signedPackageEntries(
    signer,
    overrides: overrides,
    withIcon: withIcon,
    bundle: bundle,
  ),
);

/// A bundled source (task 5.5 supplies the real one).
final class _BundledSource implements InstallSource {
  _BundledSource(this.bytes);
  final List<int> bytes;

  @override
  InstallSourceKind get kind => InstallSourceKind.bundled;

  @override
  String get origin => 'bundled';

  @override
  Stream<List<int>> open() => Stream.value(bytes);
}

/// A source whose stream is produced by [stream], counting opens.
final class _StreamSource implements InstallSource {
  _StreamSource(this.stream);
  final Stream<List<int>> Function() stream;
  var opened = 0;

  @override
  InstallSourceKind get kind => InstallSourceKind.file;

  @override
  String get origin => 'stream.golpo';

  @override
  Stream<List<int>> open() {
    opened++;
    return stream();
  }
}

/// Recursively copies [from] into [to] (files and directories).
void _copyTree(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync(followLinks: false)) {
    final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    final dest = '${to.path}/$name';
    if (e is Directory) {
      _copyTree(e, Directory(dest));
    } else if (e is File) {
      e.copySync(dest);
    }
  }
}

int _mode(String path) => FileStat.statSync(path).mode & 0x1FF;

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _other = await TestSigningKey.fromLabel(unknownLabel);
    _firstParty = FirstPartyKeys.of([_fp.key], productBuild: false);
    _fixtures = FixtureSet.read();
  });

  late Directory tmp;
  late Directory root;
  late LibraryDatabase db;
  late DateTime now;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-installer-');
    root = Directory('${tmp.path}/root')..createSync();
    db = await _openDb();
    now = DateTime.utc(2026, 12, 10, 9);
  });

  tearDown(() async {
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  TrustStore trustStore({LibraryDatabase? on, KeyRevocationCheck? isRevoked}) =>
      TrustStore(
        on ?? db,
        firstParty: _firstParty,
        clock: () => now,
        isRevoked: isRevoked,
      );

  PluginInstaller installer({
    LibraryDatabase? on,
    Directory? at,
    bool storeSafe = false,
    HostApiSupport hostApi = hostSupportedApi,
    Duration consentTimeout = const Duration(minutes: 1),
    KeyRevocationCheck? isRevoked,
    PackageRevocationCheck? isPackageRevoked,
    UpdateHandler? onUpdate,
    InstallStageObserver? onStage,
    LeftoverSecretsWipe? wipeLeftoverSecrets,
  }) => PluginInstaller(
    db: on ?? db,
    trustStore: trustStore(on: on, isRevoked: isRevoked),
    root: at ?? root,
    storeSafe: storeSafe,
    clock: () => now,
    hostApi: hostApi,
    consentTimeout: consentTimeout,
    isPackageRevoked: isPackageRevoked,
    onUpdate: onUpdate,
    onStage: onStage,
    wipeLeftoverSecrets: wipeLeftoverSecrets,
  );

  Future<InstallOutcome> installBytes(
    List<int> bytes, {
    PluginInstaller? using,
    ConsentHook consent = _accept,
    InstallCancellation? cancellation,
  }) => (using ?? installer()).install(
    PackageBytesSource(bytes, name: 'plugin.golpo'),
    consent: consent,
    cancellation: cancellation,
  );

  Future<InstallOutcome> installFixture(
    String file, {
    PluginInstaller? using,
    ConsentHook consent = _accept,
  }) => (using ?? installer()).install(
    PackageFileSource(File('${_fixtures.root.path}/$file')),
    consent: consent,
  );

  group('happy path', () {
    test('a first-party package is installed with its row, files and '
        'pin', () async {
      ConsentRequest? asked;
      final outcome = await installFixture(
        'good/first-party-search.golpo',
        consent: (r) async {
          asked = r;
          // Nothing is committed while consent is pending.
          expect(Directory('${root.path}/plugins').listSync(), isEmpty);
          return ConsentDecision.accept;
        },
      );
      expect(outcome, isA<Installed>());
      final plugin = (outcome as Installed).plugin;
      final layout = InstallLayout(root);

      expect(plugin.trust, TrustLevel.firstParty);
      expect(plugin.signerKeyId, _fp.keyId);
      expect(plugin.sourceKind, InstallSourceKind.file);
      expect(plugin.sourceValue, 'first-party-search.golpo');
      expect(plugin.installedAt, now);
      expect(plugin.enabled, isTrue);
      expect(plugin.version, plugin.manifest.version.toString());
      expect(plugin.bundleSha256, plugin.manifest.bundle.sha256);

      // The files are exactly the staged ones, in plugins/<id>/<version>/.
      final dir = layout.versionDir(plugin.pluginId, plugin.version);
      final names = dir.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names, {
        'manifest.json',
        plugin.manifest.bundle.file,
        plugin.manifest.icon!.file,
        'signature',
      });
      expect(
        Directory('${root.path}/staging').listSync(),
        isEmpty,
        reason: 'staging removed after commit',
      );
      expect(
        await installed(db).checkFiles(plugin, layout),
        isA<InstalledFilesIntact>(),
      );

      // The pin was written with the row.
      final pin = await trustStore().pinFor(plugin.pluginId);
      expect(pin!.key, _fp.key);
      expect(pin.trust, TrustLevel.firstParty);

      // Consent showed the verified facts.
      expect(asked!.pluginId, plugin.pluginId);
      expect(asked!.trust, TrustLevel.firstParty);
      expect(asked!.requiresRiskAcknowledgement, isFalse);
      expect(asked!.signerKeyId, _fp.keyId);
      expect(
        asked!.signerFingerprint!.replaceAll(' ', ''),
        _fp.key.fingerprint,
      );
      expect(asked!.capabilities, plugin.manifest.capabilities);
      expect(asked!.networkDomains, plugin.manifest.permissions.network);
      expect(asked!.sourceKind, InstallSourceKind.file);
      expect(asked!.disclosesUpdateChecks, isFalse);
    });

    test('every good fixture installs with its expected trust', () async {
      for (final item in _fixtures.good) {
        final fresh = await _openDb();
        addTearDown(fresh.close);
        final at = Directory('${tmp.path}/${item.name}')..createSync();
        final outcome = await installFixture(
          item.file,
          using: installer(on: fresh, at: at),
        );
        expect(outcome, isA<Installed>(), reason: item.file);
        final plugin = (outcome as Installed).plugin;
        expect(
          plugin.trust,
          item.expected == 'first-party'
              ? TrustLevel.firstParty
              : TrustLevel.unverified,
          reason: item.file,
        );
        expect(plugin.isSigned, item.expected != 'unsigned', reason: item.file);
        final pin = await trustStore(on: fresh).pinFor(plugin.pluginId);
        expect(pin!.isUnsigned, item.expected == 'unsigned', reason: item.file);
        expect(
          await installed(fresh).checkFiles(plugin, InstallLayout(at)),
          isA<InstalledFilesIntact>(),
          reason: item.file,
        );
      }
    });

    test('a package signed by an unknown key is unverified and its key is '
        'pinned', () async {
      ConsentRequest? asked;
      final outcome = await installBytes(
        await _package(_other),
        consent: (r) async {
          asked = r;
          return ConsentDecision.accept;
        },
      );
      final plugin = (outcome as Installed).plugin;
      expect(plugin.trust, TrustLevel.unverified);
      expect(plugin.signerKeyId, _other.keyId);
      expect((await trustStore().pinFor(_id))!.key, _other.key);
      expect(asked!.isUnverified, isTrue);
      expect(asked!.requiresRiskAcknowledgement, isTrue);
    });

    test('an unsigned package is unverified with the unsigned pin', () async {
      final outcome = await installBytes(await _package(null));
      final plugin = (outcome as Installed).plugin;
      expect(plugin.trust, TrustLevel.unverified);
      expect(plugin.signerKeyId, isNull);
      expect((await trustStore().pinFor(_id))!.isUnsigned, isTrue);
      final row = await db
          .customSelect('SELECT * FROM plugin_installs')
          .getSingle();
      expect(row.data['key_id'], isNull);
      expect(row.data['trust'], 'unverified');
    });

    test('the row holds every recorded field', () async {
      final bytes = await _package(_pub);
      final outcome = await installBytes(bytes);
      final plugin = (outcome as Installed).plugin;
      final row = await db
          .customSelect('SELECT * FROM plugin_installs')
          .getSingle();
      final manifestJson = utf8.decode(
        Uint8List.fromList(
          File(
            '${InstallLayout(root).versionDir(_id, '1.2.0').path}/'
            'manifest.json',
          ).readAsBytesSync(),
        ),
      );
      expect(row.data, {
        'plugin_id': _id,
        'version': '1.2.0',
        'trust': 'unverified',
        'key_id': _pub.keyId,
        'source_kind': 'file',
        'source_value': 'plugin.golpo',
        'installed_at_us': now.microsecondsSinceEpoch,
        'enabled': 1,
        'manifest_json': utf8.decode(
          canonicalJson(jsonDecode(manifestJson) as Map<String, Object?>),
        ),
        'manifest_sha256': sha256Hex(utf8.encode(manifestJson)),
        'bundle_file': 'plugin.js',
        'bundle_sha256': sha256Hex(utf8.encode(bundleSource)),
        'icon_file': 'icon.png',
        'icon_sha256': sha256Hex(pngIcon),
        // The revocation lock columns (feature version 8): unlocked.
        'revoked_scope': null,
        'revoked_subject': null,
        'revoked_reason': null,
        'revoked_version': null,
        'revoked_at_us': null,
        // The update-check flag (feature version 14): on by default.
        'update_checks': 1,
        'source_unpacked': 0,
      });
      final read = await installed(db).byId(_id);
      expect(read!.manifest, plugin.manifest);
      expect(read.installedAt, now);
      expect(await installed(db).all(), hasLength(1));
    });

    test('the record gives the gateway and scheduler views', () async {
      final plugin =
          ((await installBytes(await _package(_pub))) as Installed).plugin;
      final gateway = plugin.toGatewayPlugin();
      expect(gateway.pluginId, _id);
      expect(gateway.capabilities, {PluginCapability.search});
      expect(gateway.enabled, isTrue);
      final bundle = plugin.toBundle(InstallLayout(root));
      expect(bundle.sha256, plugin.bundleSha256);
      expect(File(bundle.bundlePath).existsSync(), isTrue);
    });

    test('directories are private and files are not executable', () async {
      String? stagingDir;
      await installBytes(
        await _package(_pub),
        consent: (_) async {
          final installs = Directory('${root.path}/staging').listSync();
          stagingDir = installs.single.path;
          expect(_mode(stagingDir!), 0x1C0, reason: 'staging 0700');
          final inner = Directory(stagingDir!).listSync().single.path;
          expect(_mode(inner), 0x1C0, reason: 'reader directory 0700');
          return ConsentDecision.accept;
        },
      );
      final layout = InstallLayout(root);
      expect(_mode(layout.stagingDir.path), 0x1C0);
      expect(_mode(layout.pluginsDir.path), 0x1C0);
      expect(_mode(layout.pluginDir(_id).path), 0x1C0);
      final version = layout.versionDir(_id, '1.2.0');
      expect(_mode(version.path), 0x1C0);
      for (final f in version.listSync()) {
        expect(_mode(f.path) & 0x49, 0, reason: '${f.path} executable');
      }
      expect(Directory(stagingDir!).existsSync(), isFalse);
    });

    test('the source origin is bounded and stripped of hidden '
        'characters', () async {
      final name = 'a\u202Eb\u0000c${'x' * 3000}';
      final outcome = await installer().install(
        PackageBytesSource(await _package(_pub), name: name),
        consent: _accept,
      );
      final value = (outcome as Installed).plugin.sourceValue;
      expect(value.runes.length, maxInstallOriginChars);
      expect(value, startsWith('abcxxx'));
      expect(value, endsWith('\u2026'));
      expect(
        PackageFileSource(File('/some/where/My Plugin.golpo')).origin,
        'My Plugin.golpo',
      );
    });
  });

  group('consent request', () {
    test('plugin text is stripped of bidi and zero-width characters and '
        'domains are complete', () async {
      ConsentRequest? asked;
      final outcome = await installBytes(
        await _package(
          null,
          overrides: {
            'name': 'Store\u202Egnp.exe\u200B',
            'description': 'Good\u2066 plugin',
            'capabilities': ['search', 'account'],
            'permissions': {
              'network': [
                'api.mockstore.com',
                'cdn.mockstore.com',
                'login.mockstore.com',
              ],
              'signIn': ['login.mockstore.com'],
              'secureStorage': true,
            },
          },
        ),
        consent: (r) async {
          asked = r;
          return ConsentDecision.decline;
        },
      );
      expect(outcome, isA<InstallCancelled>());
      final r = asked!;
      expect(r.name, 'Storegnp.exe');
      expect(r.description, 'Good plugin');
      expect(r.networkDomains, [
        'api.mockstore.com',
        'cdn.mockstore.com',
        'login.mockstore.com',
      ]);
      expect(r.signInDomains, ['login.mockstore.com']);
      expect(r.usesSecureStorage, isTrue);
      expect(r.showsAccountWarning, isTrue);
      expect(r.signerKeyId, isNull);
      expect(r.signerFingerprint, isNull);
      expect(r.version, '1.2.0');
      expect(r.apiVersion, '1.0');
      expect(r.settingsCount, 0);
      expect(
        () => r.capabilities.add(PluginCapability.texts),
        throwsA(anything),
      );
      expect(r.networkDomains.clear, throwsA(anything));
    });

    test('display text is cut to the limit with an ellipsis', () {
      expect(boundedDisplayText('abcdef', 4), 'abc\u2026');
      expect(boundedDisplayText('a\u202Ab\u2069c\uFEFF', 10), 'abc');
      expect(displayFingerprint('0123456789'), '0123 4567 89');
    });
  });

  group('refusals leave no residue', () {
    test(
      'every corpus package is refused with its code, before consent',
      () async {
        for (final item in _fixtures.corpus) {
          final before = await InstallState.capture(root, db);
          final outcome = await installFixture(item.file, consent: _mustNotAsk);
          expect(outcome, isA<PackageInvalid>(), reason: item.file);
          expect(
            (outcome as PackageInvalid).error.codeName,
            item.expected,
            reason: item.file,
          );
          await expectNoResidue(root, db, before);
        }
      },
    );

    test('a tampered bundle is reported as damaged', () async {
      final outcome = await installBytes(
        buildZip(
          await signedPackageEntries(_pub, storedBundle: utf8.encode('x')),
        ),
        consent: _mustNotAsk,
      );
      expect(
        (outcome as PackageInvalid).error.codeName,
        'package.hash-mismatch',
      );
      expect(outcome.userMessage, damagedPackageMessage);
      await expectNoTraceOf(root, db, _id);
    });

    test('a newer API minor needs a newer app', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_pub, overrides: {'apiVersion': '1.3'}),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<ApiIncompatibleRefused>());
      final refused = outcome as ApiIncompatibleRefused;
      expect(refused.error.codeName, 'package.api-too-new');
      expect(
        refused.userMessage,
        startsWith('This plugin needs a newer version of Golpo'),
      );
      await expectNoResidue(root, db, before);
    });

    test('a newer API major needs a newer app', () async {
      final outcome = await installBytes(
        await _package(null, overrides: {'apiVersion': '2.0'}),
        consent: _mustNotAsk,
      );
      expect(
        (outcome as ApiIncompatibleRefused).error.codeName,
        'package.api-too-new',
      );
      await expectNoTraceOf(root, db, _id);
    });

    test('a retired API major is unsupported', () async {
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(hostApi: const HostApiSupport(major: 2, minor: 0)),
        consent: _mustNotAsk,
      );
      expect(
        (outcome as ApiIncompatibleRefused).error.codeName,
        'package.api-unsupported',
      );
      await expectNoTraceOf(root, db, _id);
    });

    test('safe mode refuses a file before reading it', () async {
      final source = _StreamSource(() => Stream.value([1, 2, 3]));
      final outcome = await installer(storeSafe: true)
          .install(source, consent: _mustNotAsk);
      expect(outcome, isA<SourceNotAllowed>());
      expect(
        (outcome as InstallRefused).userMessage,
        "Installing plugins from files isn't available in this version",
      );
      expect(source.opened, 0);
      expect(root.listSync(), isEmpty, reason: 'nothing is staged');
    });

    test('safe mode refuses an unverified bundled package', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installer(storeSafe: true)
          .install(_BundledSource(await _package(_pub)), consent: _mustNotAsk);
      expect(outcome, isA<TrustNotAllowed>());
      expect((outcome as TrustNotAllowed).trust, TrustLevel.unverified);
      await expectNoResidue(root, db, before);
    });

    test('safe mode installs a first-party bundled package', () async {
      final outcome = await installer(storeSafe: true)
          .install(_BundledSource(await _package(_fp)), consent: _accept);
      final plugin = (outcome as Installed).plugin;
      expect(plugin.trust, TrustLevel.firstParty);
      expect(plugin.sourceKind, InstallSourceKind.bundled);
    });

    test('a revoked signer is refused', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_fp),
        using: installer(isRevoked: (k) => k == _fp.keyId),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<PublisherRefused>());
      expect((outcome as PublisherRefused).decision, isA<RevokedPublisher>());
      await expectNoResidue(root, db, before);
    });

    test('a revoked package hash is refused', () async {
      final before = await InstallState.capture(root, db);
      final hash = sha256Hex(utf8.encode(bundleSource));
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(isPackageRevoked: (h) => h == hash),
        consent: _mustNotAsk,
      );
      expect((outcome as PackageRevoked).bundleSha256, hash);
      await expectNoResidue(root, db, before);
    });

    test('an oversized stream is stopped while reading', () async {
      var pulled = 0;
      var cancelled = false;
      final chunk = Uint8List(64 * 1024);
      final controller = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      controller.onListen = () async {
        // Far more than the limit, never trusting any declared size.
        for (var i = 0; i < 1000 && !cancelled; i++) {
          pulled++;
          controller.add(chunk);
          await Future<void>.delayed(Duration.zero);
        }
        await controller.close();
      };
      final before = await InstallState.capture(root, db);
      final outcome = await installer().install(
        _StreamSource(() => controller.stream),
        consent: _mustNotAsk,
      );
      expect((outcome as PackageInvalid).error.codeName, 'package.too-large');
      expect(cancelled, isTrue);
      expect(
        pulled * chunk.length,
        lessThan(maxArchiveBytes + 2 * chunk.length),
      );
      await expectNoResidue(root, db, before);
    });

    test('an unreadable source is an unreadable package', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installer().install(
        PackageFileSource(File('${tmp.path}/missing.golpo')),
        consent: _mustNotAsk,
      );
      expect((outcome as PackageInvalid).error.codeName, 'package.unreadable');
      await expectNoResidue(root, db, before);
    });

    test('a version too long for a directory name is refused', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_pub, overrides: {'version': '1.0.0-${'a' * 200}'}),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<UnsafeInstallPath>());
      expect((outcome as UnsafeInstallPath).field, 'version');
      await expectNoResidue(root, db, before);
    });

    test('a traversing id never passes validation', () async {
      for (final id in ['../evil', 'org/../x', 'org.example/..', '..']) {
        final outcome = await installBytes(
          await _package(null, overrides: {'id': id}),
          consent: _mustNotAsk,
        );
        expect(
          (outcome as PackageInvalid).error.codeName,
          'manifest.invalid-field',
        );
      }
      expect(Directory('${root.path}/plugins').listSync(), isEmpty);
    });
  });

  group('already installed id', () {
    test('an unsigned package over a signed plugin is refused', () async {
      await installBytes(await _package(_pub));
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(null, overrides: {'version': '1.3.0'}),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<PublisherRefused>());
      final refused = outcome as PublisherRefused;
      expect(refused.decision, isA<UnsignedReplacingSigned>());
      expect(
        refused.userMessage,
        'This plugin is already installed from a different publisher',
      );
      await expectNoResidue(root, db, before);
    });

    test('another key for an installed id is refused', () async {
      await installBytes(await _package(_pub));
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_other, overrides: {'version': '1.3.0'}),
        consent: _mustNotAsk,
      );
      final refused = outcome as PublisherRefused;
      expect(refused.decision, isA<DifferentPublisher>());
      expect(refused.userMessage, 'This update is from a different publisher');
      await expectNoResidue(root, db, before);
    });

    test('the same key is handed to the update path', () async {
      await installBytes(await _package(_pub));
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_pub, overrides: {'version': '1.3.0'}),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<AlreadyInstalled>());
      final already = outcome as AlreadyInstalled;
      expect(already.installed.version, '1.2.0');
      expect(already.decision, isA<SamePublisher>());
      expect(already.packageVersion.toString(), '1.3.0');
      await expectNoResidue(root, db, before);
    });

    test('an update handler gets the staged package, then staging is '
        'removed', () async {
      await installBytes(await _package(_pub));
      final before = await InstallState.capture(root, db);
      UpdateCandidate? seen;
      final outcome = await installBytes(
        await _package(_pub, overrides: {'version': '1.3.0'}),
        using: installer(
          onUpdate: (c) async {
            seen = c;
            expect(c.package.staged.directory.existsSync(), isTrue);
            return InstallConflict(c.installed.pluginId);
          },
        ),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<InstallConflict>());
      expect(seen!.installed.pluginId, _id);
      expect(seen!.decision, isA<SamePublisher>());
      expect(seen!.package.manifest.version.toString(), '1.3.0');
      await expectNoResidue(root, db, before);
    });

    test('a pin left without a row still protects the id', () async {
      final store = trustStore();
      await store.commit(
        await store.evaluate(pluginId: _id, signer: _pub.key) as PinAccepted,
      );
      final outcome = await installBytes(
        await _package(null),
        consent: _mustNotAsk,
      );
      expect(
        (outcome as PublisherRefused).decision,
        isA<UnsignedReplacingSigned>(),
      );
    });
  });

  // open-store-plugins design D6; docs/platform-config.md: iOS keeps keychain
  // items when the app is deleted.
  group('secrets left under the id', () {
    late InMemorySecureKeyValueStore keychain;
    late PluginSecureStorageService secure;
    late int wipes;

    setUp(() {
      keychain = InMemorySecureKeyValueStore();
      secure = PluginSecureStorageService(
        store: keychain,
        secrets: InMemorySecretRegistry(),
      );
      wipes = 0;
    });

    Future<void> wipe(PluginManifest manifest) {
      wipes++;
      return secure.deleteForPlugin(manifest.id);
    }

    test('are gone before a fresh install writes anything', () async {
      keychain.seed(securePluginItemKey(_id, 'token'), 'TEST-ONLY-leftover');
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(
          wipeLeftoverSecrets: wipe,
          onStage: (stage) async {
            if (stage.index >= InstallStage.targetPrepared.index) {
              expect(keychain.items, isEmpty, reason: stage.name);
            }
          },
        ),
      );
      expect(outcome, isA<Installed>());
      expect(wipes, 1);
      expect(await secure.get(_id, 'token'), isNull);
    });

    test('are kept by an update', () async {
      final updater = PluginUpdater(
        db: db,
        trustStore: trustStore(),
        root: root,
        storeSafe: false,
        clock: () => now,
        wipeLeftoverSecrets: wipe,
      );
      expect(
        await installBytes(
          await _package(_pub, overrides: {'version': '1.0.0'}),
          using: updater.installer,
        ),
        isA<Installed>(),
      );
      await secure.set(_id, 'token', 'TEST-ONLY-mine');
      expect(
        await installBytes(
          await _package(_pub, overrides: {'version': '1.1.0'}),
          using: updater.installer,
        ),
        isA<Updated>(),
      );
      expect(wipes, 1, reason: 'only the fresh install');
      expect(await secure.get(_id, 'token'), 'TEST-ONLY-mine');
    });

    test('are not touched by an install the user declines', () async {
      keychain.seed(securePluginItemKey(_id, 'token'), 'TEST-ONLY-leftover');
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(wipeLeftoverSecrets: wipe),
        consent: (_) async => ConsentDecision.decline,
      );
      expect(outcome, isA<InstallCancelled>());
      expect(wipes, 0);
    });

    test('fail the install, which stores nothing, when they cannot be '
        'deleted', () async {
      keychain.seed(securePluginItemKey(_id, 'token'), 'TEST-ONLY-leftover');
      final before = await InstallState.capture(root, db);
      keychain.failNext(
        SecureStoreOperation.delete,
        SecureStoreFailure.unavailable,
      );
      final failing = installer(wipeLeftoverSecrets: wipe);
      final outcome = await installBytes(await _package(_pub), using: failing);
      expect(
        (outcome as InstallFailed).failure,
        InstallFailure.leftoverSecrets,
      );
      await expectNoResidue(root, db, before);

      // The keychain works again: the next try installs.
      expect(
        await installBytes(await _package(_pub), using: failing),
        isA<Installed>(),
      );
      expect(await secure.get(_id, 'token'), isNull);
    });
  });

  group('cancellation', () {
    for (final (name, hook, reason)
        in <(String, ConsentHook, InstallCancelReason)>[
          (
            'declined',
            (_) async => ConsentDecision.decline,
            InstallCancelReason.declined,
          ),
          (
            'throws',
            (_) async => throw StateError('screen failed'),
            InstallCancelReason.consentFailed,
          ),
          (
            'throws synchronously',
            (_) => throw StateError('sync'),
            InstallCancelReason.consentFailed,
          ),
          (
            'never answers',
            (_) => Completer<ConsentDecision>().future,
            InstallCancelReason.timedOut,
          ),
        ]) {
      test('consent $name: cancelled with no trace', () async {
        final before = await InstallState.capture(root, db);
        final outcome = await installBytes(
          await _package(_pub),
          using: installer(consentTimeout: const Duration(milliseconds: 50)),
          consent: hook,
        );
        expect(outcome, isA<InstallCancelled>());
        expect((outcome as InstallCancelled).reason, reason);
        expect(outcome.stage, InstallStage.consent);
        await expectNoResidue(root, db, before);
        await expectNoTraceOf(root, db, _id);
      });
    }

    test('a late accept after a timeout is ignored', () async {
      final late = Completer<ConsentDecision>();
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(consentTimeout: const Duration(milliseconds: 20)),
        consent: (_) => late.future,
      );
      late.complete(ConsentDecision.accept);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        (outcome as InstallCancelled).reason,
        InstallCancelReason.timedOut,
      );
      await expectNoTraceOf(root, db, _id);
    });

    test('cancelling while consent is shown', () async {
      final cancel = InstallCancellation();
      final outcome = await installBytes(
        await _package(_pub),
        cancellation: cancel,
        consent: (_) {
          cancel.cancel();
          return Completer<ConsentDecision>().future;
        },
      );
      expect(
        (outcome as InstallCancelled).reason,
        InstallCancelReason.cancelled,
      );
      await expectNoTraceOf(root, db, _id);
    });

    test('cancelling while the source is read', () async {
      final cancel = InstallCancellation();
      final bytes = await _package(_pub);
      final source = _StreamSource(() async* {
        yield bytes.sublist(0, 10);
        cancel.cancel();
        yield bytes.sublist(10);
      });
      final outcome = await installer().install(
        source,
        consent: _mustNotAsk,
        cancellation: cancel,
      );
      expect(
        (outcome as InstallCancelled).reason,
        InstallCancelReason.cancelled,
      );
      expect(outcome.stage, InstallStage.staging);
      await expectNoTraceOf(root, db, _id);
    });

    for (final stage in [
      InstallStage.staging,
      InstallStage.validating,
      InstallStage.trust,
      InstallStage.consent,
      InstallStage.committing,
    ]) {
      test('cancelled at ${stage.name}: no trace', () async {
        final before = await InstallState.capture(root, db);
        final cancel = InstallCancellation();
        final outcome = await installBytes(
          await _package(_pub),
          using: installer(
            onStage: (s) async {
              if (s == stage) cancel.cancel();
            },
          ),
          cancellation: cancel,
        );
        expect(outcome, isA<InstallCancelled>());
        expect((outcome as InstallCancelled).stage, stage);
        await expectNoResidue(root, db, before);
      });
    }

    for (final stage in [
      InstallStage.targetPrepared,
      InstallStage.filesMoved,
      InstallStage.recorded,
    ]) {
      test('cancelling at ${stage.name} is too late: installed', () async {
        final cancel = InstallCancellation();
        final outcome = await installBytes(
          await _package(_pub),
          using: installer(
            onStage: (s) async {
              if (s == stage) cancel.cancel();
            },
          ),
          cancellation: cancel,
        );
        expect(outcome, isA<Installed>());
      });
    }

    for (final stage in InstallStage.values.where(
      (s) => s != InstallStage.recorded,
    )) {
      test('an exception at ${stage.name} leaves no trace', () async {
        final before = await InstallState.capture(root, db);
        await expectLater(
          installBytes(
            await _package(_pub),
            using: installer(
              onStage: (s) async {
                if (s == stage) throw StateError('boom at ${s.name}');
              },
            ),
          ),
          throwsStateError,
        );
        await expectNoResidue(root, db, before);
      });
    }

    test('an exception after the commit keeps the install', () async {
      await expectLater(
        installBytes(
          await _package(_pub),
          using: installer(
            onStage: (s) async {
              if (s == InstallStage.recorded) throw StateError('late');
            },
          ),
        ),
        throwsStateError,
      );
      final plugin = await installed(db).byId(_id);
      expect(
        await installed(db).checkFiles(plugin!, InstallLayout(root)),
        isA<InstalledFilesIntact>(),
      );
      expect(Directory('${root.path}/staging').listSync(), isEmpty);
    });

    test('files changed between validation and commit are refused', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(
          onStage: (s) async {
            if (s != InstallStage.targetPrepared) return;
            final install = Directory('${root.path}/staging').listSync().single;
            final staged = (install as Directory).listSync().single;
            File('${staged.path}/plugin.js')
                .writeAsStringSync('evil()', mode: FileMode.append);
          },
        ),
      );
      expect(outcome, isA<InstallFailed>());
      expect((outcome as InstallFailed).failure, InstallFailure.filesChanged);
      await expectNoResidue(root, db, before);
    });

    test('a file added to staging before commit is refused', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(
          onStage: (s) async {
            if (s != InstallStage.consent) return;
            final install = Directory('${root.path}/staging').listSync().single;
            final staged = (install as Directory).listSync().single;
            File('${staged.path}/extra.js').writeAsStringSync('evil()');
          },
        ),
      );
      expect((outcome as InstallFailed).failure, InstallFailure.filesChanged);
      await expectNoResidue(root, db, before);
    });

    test('the bytes source copies its input', () async {
      final bytes = await _package(_pub);
      final source = PackageBytesSource(bytes);
      bytes.fillRange(0, bytes.length, 0);
      expect(
        await installer().install(source, consent: _accept),
        isA<Installed>(),
      );
    });

    test('a failing storage root is a storage failure', () async {
      final outside = Directory('${tmp.path}/outside')..createSync();
      Link('${root.path}/plugins').createSync(outside.path);
      final outcome = await installBytes(
        await _package(_pub),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<InstallFailed>());
      expect((outcome as InstallFailed).failure, InstallFailure.storage);
      expect(outside.listSync(), isEmpty);
      expect(await installed(db).all(), isEmpty);
    });
  });

  group('crash recovery', () {
    late File dbFile;
    late LibraryDatabase fileDb;

    setUp(() async {
      dbFile = File('${tmp.path}/library.sqlite');
      fileDb = await _openDb(dbFile);
    });

    tearDown(() async {
      await fileDb.close();
    });

    /// Runs an install that "crashes" (hangs forever) when it reaches
    /// [stage], copies the disk state at that instant, and returns a
    /// fresh installer over the copy, as after a restart.
    Future<(PluginInstaller, LibraryDatabase, Directory)> crashAt(
      InstallStage stage,
    ) async {
      final reached = Completer<void>();
      final crashing = installer(
        on: fileDb,
        onStage: (s) async {
          if (s == stage) {
            reached.complete();
            await Completer<void>().future;
          }
        },
      );
      unawaited(
        crashing.install(
          PackageBytesSource(await _package(_pub)),
          consent: _accept,
        ),
      );
      await reached.future;
      final copyRoot = Directory('${tmp.path}/after-crash');
      _copyTree(root, copyRoot);
      final copyDbFile = dbFile.copySync('${tmp.path}/after-crash.sqlite');
      final restarted = LibraryDatabase(NativeDatabase(copyDbFile));
      addTearDown(restarted.close);
      return (installer(on: restarted, at: copyRoot), restarted, copyRoot);
    }

    for (final stage in [
      InstallStage.validating,
      InstallStage.consent,
      InstallStage.committing,
      InstallStage.targetPrepared,
      InstallStage.filesMoved,
    ]) {
      test('a crash at ${stage.name} recovers to the old state', () async {
        final (recovering, restartedDb, copyRoot) = await crashAt(stage);
        final report = await recovering.recover();
        expect(report.removed, isNotEmpty);
        expect(report.damaged, isEmpty);
        await expectNoTraceOf(copyRoot, restartedDb, _id);
        expect(Directory('${copyRoot.path}/plugins').listSync(), isEmpty);
        // The recovered state accepts a fresh install of the same package.
        final again = await installBytes(
          await _package(_pub),
          using: recovering,
        );
        expect(again, isA<Installed>());
        expect((await recovering.recover()).isClean, isTrue);
      });
    }

    test('a crash after the row recovers to the new state', () async {
      final (recovering, restartedDb, copyRoot) = await crashAt(
        InstallStage.recorded,
      );
      final report = await recovering.recover();
      expect(report.damaged, isEmpty);
      expect(report.removed.every((p) => p.startsWith('staging/')), isTrue);
      final plugin = await installed(restartedDb).byId(_id);
      expect(plugin, isNotNull);
      expect(
        await installed(restartedDb)
            .checkFiles(plugin!, InstallLayout(copyRoot)),
        isA<InstalledFilesIntact>(),
      );
      expect((await trustStore(on: restartedDb).pinFor(_id))!.key, _pub.key);
    });

    test('a rolled-back transaction removes the moved files', () async {
      // Another writer pins the id while consent is shown: the pin commit
      // conflicts, and the row written in the same transaction is undone.
      final store = trustStore();
      final outcome = await installBytes(
        await _package(_pub),
        consent: (_) async {
          await store.commit(
            await store.evaluate(pluginId: _id, signer: _pub.key)
                as PinAccepted,
          );
          return ConsentDecision.accept;
        },
      );
      expect(outcome, isA<InstallConflict>());
      expect(await installed(db).all(), isEmpty);
      expect(Directory('${root.path}/plugins').listSync(), isEmpty);
      expect(Directory('${root.path}/staging').listSync(), isEmpty);
    });
  });

  group('recover', () {
    test(
      'removes leftovers and reports damaged rows and orphan pins',
      () async {
        final plugin =
            ((await installBytes(await _package(_pub))) as Installed).plugin;
        final second = (await installBytes(
          await _package(null, overrides: {'id': 'org.example.second'}),
        ) as Installed).plugin;
        final layout = InstallLayout(root);
        // Leftovers of interrupted installs.
        Directory('${root.path}/staging/install-old/golpo-staging-x')
            .createSync(recursive: true);
        File('${root.path}/staging/stray').writeAsStringSync('x');
        Directory('${root.path}/plugins/org.example.orphan/1.0.0')
            .createSync(recursive: true);
        Directory('${layout.pluginDir(_id).path}/0.9.0').createSync();
        Directory('${root.path}/plugins/.tmp-abc').createSync();
        File('${root.path}/plugins/file').writeAsStringSync('x');
        final outside = Directory('${tmp.path}/outside')..createSync();
        File('${outside.path}/keep').writeAsStringSync('keep');
        Link('${root.path}/plugins/org.example.link').createSync(outside.path);
        // A row whose directory vanished, and a pin without a row.
        layout
            .versionDir(second.pluginId, second.version)
            .deleteSync(recursive: true);
        final store = trustStore();
        await store.commit(
          await store.evaluate(pluginId: 'org.example.pinned', signer: null)
              as PinAccepted,
        );

        final report = await installer().recover();
        expect(report.removed, [
          'plugins/.tmp-abc',
          'plugins/file',
          'plugins/org.example.link',
          'plugins/org.example.orphan',
          'plugins/$_id/0.9.0',
          'staging/install-old',
          'staging/stray',
        ]);
        expect(report.damaged, ['org.example.second']);
        expect(report.orphanPins, ['org.example.pinned']);
        expect(File('${outside.path}/keep').readAsStringSync(), 'keep');
        expect(
          await installed(db).checkFiles(plugin, layout),
          isA<InstalledFilesIntact>(),
        );
        expect(Directory('${root.path}/staging').listSync(), isEmpty);
        expect(
          Directory('${root.path}/plugins')
              .listSync()
              .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
              .toSet(),
          {_id, 'org.example.second'},
        );
      },
    );

    test('an invalid row is reported as damaged', () async {
      await installBytes(await _package(_pub));
      await db.customStatement("UPDATE plugin_installs SET version = '../x'");
      final report = await installer().recover();
      expect(report.damaged, [_id]);
      await expectLater(
        installed(db).byId(_id),
        throwsA(isA<InstalledPluginCorruptionException>()),
      );
    });

    test('does not touch the staging of an install in progress', () async {
      final waiting = Completer<ConsentDecision>();
      final atConsent = Completer<void>();
      final pending = installBytes(
        await _package(_pub),
        consent: (_) {
          atConsent.complete();
          return waiting.future;
        },
      );
      await atConsent.future;
      final report = await installer().recover();
      expect(report.removed, isEmpty);
      waiting.complete(ConsentDecision.accept);
      expect(await pending, isA<Installed>());
    });
  });

  group('concurrency', () {
    test('of two installs of one id exactly one commits', () async {
      final gate = Completer<void>();
      var waiting = 0;
      final bothAsked = Completer<void>();
      Future<ConsentDecision> hook(ConsentRequest _) async {
        if (++waiting == 2) bothAsked.complete();
        await gate.future;
        return ConsentDecision.accept;
      }

      final a = installBytes(await _package(_pub), consent: hook);
      final b = installer().install(
        PackageBytesSource(
          await _package(_pub, overrides: {'version': '1.3.0'}),
        ),
        consent: hook,
      );
      await bothAsked.future;
      gate.complete();
      final outcomes = await Future.wait([a, b]);
      expect(outcomes.whereType<Installed>(), hasLength(1));
      expect(outcomes.whereType<InstallConflict>(), hasLength(1));
      final winner = outcomes.whereType<Installed>().single.plugin;
      expect(
        InstallLayout(root)
            .pluginDir(_id)
            .listSync()
            .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty)),
        [winner.version],
      );
      expect(Directory('${root.path}/staging').listSync(), isEmpty);
      expect((await trustStore().pinFor(_id))!.revision, 1);
    });

    test('installs of different ids are independent', () async {
      final slow = Completer<ConsentDecision>();
      final atConsent = Completer<void>();
      final first = installBytes(
        await _package(_pub),
        consent: (_) {
          atConsent.complete();
          return slow.future;
        },
      );
      await atConsent.future;
      final second = await installBytes(
        await _package(_other, overrides: {'id': 'org.example.other'}),
      );
      expect(second, isA<Installed>());
      slow.complete(ConsentDecision.accept);
      expect(await first, isA<Installed>());
      expect((await installed(db).all()).map((p) => p.pluginId), [
        'org.example.other',
        _id,
      ]);
    });
  });

  group('paths', () {
    test('path segments are checked at the boundary', () {
      for (final bad in [
        '',
        '.',
        '..',
        '...',
        '.hidden',
        'a/b',
        r'a\b',
        '../x',
        'a..b',
        'a:b',
        'a\u0000b',
        'caf\u00E9',
        '-a',
        'x' * 129,
      ]) {
        expect(installPathSegmentProblem(bad), isNotNull, reason: bad);
        expect(
          () => InstallLayout(root).versionDir('org.example.ok', bad),
          throwsArgumentError,
          reason: bad,
        );
        expect(
          () => InstallLayout(root).pluginDir(bad),
          throwsArgumentError,
          reason: bad,
        );
      }
      for (final ok in [
        'org.example.plugin',
        '1.0.0',
        '1.0.0-beta.1+build.5',
        'x' * 128,
      ]) {
        expect(installPathSegmentProblem(ok), isNull, reason: ok);
      }
    });

    test('an id equal to another entry ignoring case is refused', () async {
      Directory('${root.path}/plugins/Org.Librivox.Catalog')
          .createSync(recursive: true);
      final before = await InstallState.capture(root, db);
      final outcome = await installBytes(await _package(_pub));
      expect(outcome, isA<InstallPathCollision>());
      expect(
        (outcome as InstallPathCollision).existingName,
        'Org.Librivox.Catalog',
      );
      await expectNoResidue(root, db, before);
    });

    test('residue at plugins/<id> is replaced, never merged', () async {
      final residue = Directory('${root.path}/plugins/$_id/1.2.0')
        ..createSync(recursive: true);
      File('${residue.path}/evil.js').writeAsStringSync('evil');
      File('${root.path}/plugins/$_id/other').writeAsStringSync('x');
      final plugin =
          ((await installBytes(await _package(_pub))) as Installed).plugin;
      final layout = InstallLayout(root);
      expect(
        layout
            .pluginDir(_id)
            .listSync()
            .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty)),
        ['1.2.0'],
      );
      expect(
        await installed(db).checkFiles(plugin, layout),
        isA<InstalledFilesIntact>(),
      );
    });

    test('a link at plugins/<id> is removed, not followed', () async {
      final outside = Directory('${tmp.path}/outside')..createSync();
      File('${outside.path}/keep').writeAsStringSync('keep');
      Directory('${root.path}/plugins').createSync();
      Link('${root.path}/plugins/$_id').createSync(outside.path);
      final outcome = await installBytes(await _package(_pub));
      expect(outcome, isA<Installed>());
      expect(outside.listSync().map((e) => e.path), ['${outside.path}/keep']);
      expect(
        FileSystemEntity.typeSync(
          '${root.path}/plugins/$_id',
          followLinks: false,
        ),
        FileSystemEntityType.directory,
      );
    });
  });

  group('tampering after install is detected at load', () {
    late InstalledPlugin plugin;
    late InstallLayout layout;
    late Directory dir;

    setUp(() async {
      plugin = ((await installBytes(await _package(_pub))) as Installed).plugin;
      layout = InstallLayout(root);
      dir = layout.versionDir(_id, plugin.version);
    });

    Future<InstalledFilesCheck> check() async =>
        installed(db).checkFiles((await installed(db).byId(_id))!, layout);

    test('a changed bundle', () async {
      File('${dir.path}/plugin.js').writeAsStringSync('evil()');
      final result = await check();
      expect(result, isA<InstalledFilesDamaged>());
      expect(
        (result as InstalledFilesDamaged).problem,
        InstalledFilesProblem.hashMismatch,
      );
      expect(result.entry, 'plugin.js');
    });

    test('a changed manifest', () async {
      File('${dir.path}/manifest.json').writeAsStringSync('{}');
      expect(
        ((await check()) as InstalledFilesDamaged).problem,
        InstalledFilesProblem.hashMismatch,
      );
    });

    test('an extra file', () async {
      File('${dir.path}/extra.js').writeAsStringSync('x');
      expect(
        ((await check()) as InstalledFilesDamaged).problem,
        InstalledFilesProblem.unexpectedEntry,
      );
    });

    test('a bundle replaced by a link', () async {
      final outside = File('${tmp.path}/evil.js')..writeAsStringSync('x');
      File('${dir.path}/plugin.js').deleteSync();
      Link('${dir.path}/plugin.js').createSync(outside.path);
      expect(
        ((await check()) as InstalledFilesDamaged).problem,
        InstalledFilesProblem.unexpectedEntry,
      );
    });

    test('a missing file or directory', () async {
      File('${dir.path}/icon.png').deleteSync();
      expect(
        ((await check()) as InstalledFilesDamaged).problem,
        InstalledFilesProblem.missing,
      );
      dir.deleteSync(recursive: true);
      expect(
        ((await check()) as InstalledFilesDamaged).problem,
        InstalledFilesProblem.missing,
      );
    });

    test('an edited row fails closed', () async {
      await db.customStatement(
        "UPDATE plugin_installs SET bundle_sha256 = '${'0' * 64}'",
      );
      await expectLater(
        installed(db).byId(_id),
        throwsA(isA<InstalledPluginCorruptionException>()),
      );
    });
  });

  group('migration', () {
    test('version 4 with data becomes version 5 and keeps the data', () async {
      final old = LibraryDatabase(NativeDatabase.memory());
      addTearDown(old.close);
      final steps = pluginLibraryFeature().steps;
      expect(steps.map((s) => s.toVersion).take(5), [1, 2, 3, 4, 5]);
      expect(steps[4].name, pluginInstallsStepName);
      for (final step in steps.take(4)) {
        await step.apply(_Ctx(old));
      }
      await old.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
        ['p', 1, 'info', 'hello', 0, 70],
      );
      await old.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        'VALUES (?, ?, ?, ?)',
        ['p', 'k', '{"v":1}', 80],
      );
      final store = trustStore(on: old);
      await store.commit(
        await store.evaluate(pluginId: 'org.example.kept', signer: _pub.key)
            as PinAccepted,
      );

      await steps[4].apply(_Ctx(old));
      // The install below reads the current row shape (later columns).
      for (final step in steps.skip(5)) {
        await step.apply(_Ctx(old));
      }

      expect(
        (await old.customSelect('SELECT message FROM plugin_logs').get()).single
            .read<String>('message'),
        'hello',
      );
      expect(
        (await old.customSelect('SELECT value FROM plugin_kv').get()).single
            .read<String>('value'),
        '{"v":1}',
      );
      expect((await store.pinFor('org.example.kept'))!.key, _pub.key);
      final outcome = await installBytes(
        await _package(_pub),
        using: installer(on: old),
      );
      expect(outcome, isA<Installed>());
      expect(await installed(old).all(), hasLength(1));
    });

    test('the feature registers plugin_installs under the plugin prefix', () {
      final registry = LibraryFeatureRegistry()
        ..register(pluginLibraryFeature());
      expect(registry.features.single.tables, contains(pluginInstallsTable));
      expect(registry.features.single.latestVersion, greaterThanOrEqualTo(5));
    });

    test('the table refuses inconsistent rows', () async {
      Future<void> insert(Map<String, Object?> changes) {
        final row = <String, Object?>{
          'plugin_id': 'org.example.x',
          'version': '1.0.0',
          'trust': 'first-party',
          'key_id': _fp.keyId,
          'source_kind': 'file',
          'source_value': '',
          'installed_at_us': 0,
          'enabled': 1,
          'manifest_json': '{}',
          'manifest_sha256': '0' * 64,
          'bundle_file': 'plugin.js',
          'bundle_sha256': '0' * 64,
          'icon_file': null,
          'icon_sha256': null,
          ...changes,
        };
        return db.customStatement(
          'INSERT INTO plugin_installs (${row.keys.join(', ')}) '
          'VALUES (${List.filled(row.length, '?').join(', ')})',
          row.values.toList(),
        );
      }

      for (final bad in <Map<String, Object?>>[
        {'trust': 'verified'},
        {'key_id': null},
        {'source_kind': 'registry'},
        {'enabled': 2},
        {'bundle_sha256': 'short'},
        {'icon_file': 'icon.png'},
      ]) {
        await expectLater(insert(bad), throwsA(anything), reason: '$bad');
      }
      await insert({});
      final n = await db
          .customSelect(
            'SELECT COUNT(*) AS n FROM plugin_installs WHERE plugin_id = ?',
            variables: [const Variable<String>('org.example.x')],
          )
          .getSingle();
      expect(n.read<int>('n'), 1);
    });
  });
}

InstalledPluginStore installed(LibraryDatabase db) => InstalledPluginStore(db);
