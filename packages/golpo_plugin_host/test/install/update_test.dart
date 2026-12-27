// Tests for the update path (task 5.6 of add-plugin-runtime).
//
// Every key here is a TEST ONLY key: the tools/plugin-fixtures labels, and
// one more label of the same kind for rotation and first-party successor
// targets. Packages are built by the fixture generator's library
// (`signedPackageEntries`), deterministically from those labels.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
import 'package:test/test.dart';

import '../support/install_residue.dart';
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

const _id = 'org.librivox.catalog';

/// A TEST ONLY label for keys that rotations and successors move to.
const _rotationTargetLabel = 'golpo TEST ONLY rotation target key';

/// A TEST ONLY label for a second first-party key (successor).
const _successorLabel = 'golpo TEST ONLY first-party successor key';

late TestSigningKey _fp; // TEST ONLY first-party key
late TestSigningKey _fp2; // TEST ONLY second first-party key
late TestSigningKey _pub; // TEST ONLY publisher key
late TestSigningKey _other; // TEST ONLY unknown key
late TestSigningKey _k3; // TEST ONLY rotation target key
late FirstPartyKeys _firstParty;

Future<ConsentDecision> _accept(ConsentRequest _) async =>
    ConsentDecision.accept;

Future<ConsentDecision> _mustNotAsk(ConsentRequest r) async =>
    fail('consent must not be asked for $r');

String _bundle(String tag) =>
    'function search() { return ["$tag"]; }\n'
    'function getDetails() { return null; }\n';

/// A package of [id] at [version] signed by [signer] (unsigned when null).
Future<Uint8List> _pkg(
  TestSigningKey? signer, {
  String version = '1.2.0',
  String id = _id,
  List<String> caps = const ['search'],
  List<String> network = const ['librivox.org'],
  List<String>? signIn,
  bool secureStorage = true,
  String? bundle,
}) async => buildZip(
  await signedPackageEntries(
    signer,
    bundle: utf8.encode(bundle ?? _bundle(version)),
    overrides: {
      'id': id,
      'version': version,
      'capabilities': caps,
      'permissions': {
        'network': network,
        'signIn': ?signIn,
        'secureStorage': secureStorage,
      },
    },
  ),
);

/// A signed rotation statement file.
Future<Uint8List> _rotation(
  TestSigningKey signer, {
  required String to,
  int sequence = 1,
  String pluginId = _id,
}) async {
  final body = RotationStatement.body(
    pluginId: pluginId,
    fromKeyId: signer.keyId,
    toKeyId: to,
    sequence: sequence,
  );
  return RotationStatement.encode(
    body,
    await signer.signBytes(RotationStatement.messageToSign(body)),
  );
}

/// A link source (task 5.14 supplies the real one).
final class _LinkSource implements InstallSource {
  _LinkSource(this.bytes, {this.kind = InstallSourceKind.url});
  final List<int> bytes;

  @override
  final InstallSourceKind kind;

  @override
  String get origin => kind == InstallSourceKind.bundled
      ? 'bundled'
      : 'https://github.com/example/plugin';

  @override
  Stream<List<int>> open() => Stream.value(bytes);
}

/// Recursively copies [from] into [to].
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

/// A validated manifest for the diff tests.
PluginManifest _manifest({
  List<String> caps = const ['search'],
  List<String> network = const ['librivox.org'],
  List<String>? signIn,
  bool secureStorage = false,
  String apiVersion = '1.0',
}) {
  final json = PluginPackageFixture.valid().withManifest({
    'apiVersion': apiVersion,
    'capabilities': caps,
    'permissions': {
      'network': network,
      'signIn': ?signIn,
      // The account capability requires secure storage.
      'secureStorage': secureStorage || caps.contains('account'),
    },
  }).manifestJson();
  final result = validateManifest(json);
  if (result.manifest == null) {
    throw StateError('invalid test manifest: ${result.errors}');
  }
  return result.manifest!;
}

PermissionDiff _diff(
  PluginManifest a,
  PluginManifest b, {
  TrustLevel trustA = TrustLevel.unverified,
  TrustLevel trustB = TrustLevel.unverified,
  String? signerA = 'k',
  String? signerB = 'k',
}) => PermissionDiff.between(
  before: a,
  after: b,
  trustBefore: trustA,
  trustAfter: trustB,
  signerBefore: signerA,
  signerAfter: signerB,
);

SemanticVersion _v(String text) => SemanticVersion.tryParse(text)!;

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _fp2 = await TestSigningKey.fromLabel(_successorLabel);
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _other = await TestSigningKey.fromLabel(unknownLabel);
    _k3 = await TestSigningKey.fromLabel(_rotationTargetLabel);
    _firstParty = FirstPartyKeys.of([_fp.key], productBuild: false);
  });

  // -------------------------------------------------------------------------
  group('version rule', () {
    final rows = <(String, String, UpdateRefusal?)>[
      ('1.2.0', '1.3.0', null),
      ('1.2.0', '1.2.1', null),
      ('1.2.0', '2.0.0', null),
      ('1.2.0', '1.1.9', UpdateRefusal.downgrade),
      ('1.2.0', '0.9.0', UpdateRefusal.downgrade),
      ('1.2.0', '1.2.0', UpdateRefusal.sameVersion),
      // Build metadata has no precedence: never an update, either way.
      ('1.2.0+1', '1.2.0+2', UpdateRefusal.sameVersion),
      ('1.2.0+2', '1.2.0+1', UpdateRefusal.sameVersion),
      ('1.2.0', '1.2.0+build.7', UpdateRefusal.sameVersion),
      // Pre-releases order below their release.
      ('1.2.0', '1.3.0-beta.1', null),
      ('1.3.0-beta.1', '1.3.0', null),
      ('1.3.0', '1.3.0-beta.1', UpdateRefusal.downgrade),
      ('1.3.0-beta.2', '1.3.0-beta.10', null),
      ('1.3.0-beta.10', '1.3.0-beta.2', UpdateRefusal.downgrade),
      ('1.3.0-alpha', '1.3.0-beta', null),
      ('1.3.0-beta', '1.3.0-beta.1', null),
      // Greater by precedence, but one directory on a case-insensitive
      // file system.
      ('1.3.0-Beta', '1.3.0-beta', UpdateRefusal.versionCollision),
    ];
    for (final (installed, offered, expected) in rows) {
      test('$installed -> $offered: ${expected?.name ?? 'update'}', () {
        expect(
          updateVersionRefusal(installed: _v(installed), offered: _v(offered)),
          expected,
        );
      });
    }
  });

  // -------------------------------------------------------------------------
  group('permission diff', () {
    test('the same manifest is no change', () {
      final m = _manifest(
        caps: ['account', 'search'],
        network: ['*.mockstore.test', 'librivox.org'],
        signIn: ['login.mockstore.test'],
        secureStorage: true,
      );
      final d = _diff(m, m);
      expect(d.isEmpty, isTrue);
      expect(d.requiresConsent, isFalse);
    });

    test('a re-spelled domain is no change', () {
      final d = _diff(
        _manifest(network: ['librivox.org']),
        _manifest(network: ['LibriVox.ORG']),
      );
      expect(d.addedNetworkDomains, isEmpty);
      expect(d.removedNetworkDomains, isEmpty);
    });

    // (description, before, after, check)
    final table =
        <
          (
            String,
            PluginManifest Function(),
            PluginManifest Function(),
            void Function(PermissionDiff),
          )
        >[
          (
            'added domain',
            _manifest,
            () => _manifest(network: ['librivox.org', 'analytics.example.com']),
            (d) {
              expect(d.addedNetworkDomains, ['analytics.example.com']);
              expect(d.removedNetworkDomains, isEmpty);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'removed domain only',
            () => _manifest(network: ['librivox.org', 'archive.org']),
            () => _manifest(network: ['librivox.org']),
            (d) {
              expect(d.removedNetworkDomains, ['archive.org']);
              expect(d.addedNetworkDomains, isEmpty);
              expect(d.requiresConsent, isFalse);
              expect(d.isEmpty, isFalse);
            },
          ),
          (
            'any website added',
            _manifest,
            () => _manifest(network: ['librivox.org', '*'], apiVersion: '1.3'),
            (d) {
              expect(d.addedNetworkDomains, ['*']);
              expect(d.removedNetworkDomains, isEmpty);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'any website added to a plugin with no network access',
            () => _manifest(network: []),
            () => _manifest(network: ['*'], apiVersion: '1.3'),
            (d) {
              expect(d.addedNetworkDomains, ['*']);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'any website dropped',
            () => _manifest(network: ['*', 'librivox.org'], apiVersion: '1.3'),
            () => _manifest(network: ['librivox.org', '*.archive.org']),
            (d) {
              expect(d.addedNetworkDomains, isEmpty);
              expect(d.removedNetworkDomains, ['*']);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'named public hosts beside any website',
            () => _manifest(network: ['*'], apiVersion: '1.3'),
            () => _manifest(
              network: ['*', 'archive.org', '*.cdn.example.com'],
              apiVersion: '1.3',
            ),
            (d) {
              expect(d.addedNetworkDomains, isEmpty);
              expect(d.removedNetworkDomains, isEmpty);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'a host that any website never covered',
            () => _manifest(network: ['*'], apiVersion: '1.3'),
            () => _manifest(
              network: ['*', 'store.golpo.test', '*.mockstore.test'],
              apiVersion: '1.3',
            ),
            (d) {
              expect(d.addedNetworkDomains, [
                'store.golpo.test',
                '*.mockstore.test',
              ]);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'exact host widened to a wildcard',
            () => _manifest(network: ['api.example.com']),
            () => _manifest(network: ['*.example.com']),
            (d) {
              expect(d.addedNetworkDomains, ['*.example.com']);
              expect(d.removedNetworkDomains, isEmpty, reason: 'still covered');
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'wildcard narrowed to an exact host',
            () => _manifest(network: ['*.example.com']),
            () => _manifest(network: ['api.example.com']),
            (d) {
              expect(d.addedNetworkDomains, isEmpty, reason: 'already covered');
              expect(d.removedNetworkDomains, ['*.example.com']);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'new host already covered by an old wildcard',
            () => _manifest(network: ['*.example.com']),
            () => _manifest(network: ['*.example.com', 'cdn.example.com']),
            (d) {
              expect(d.addedNetworkDomains, isEmpty);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'apex is not covered by its wildcard',
            () => _manifest(network: ['*.example.com']),
            () => _manifest(network: ['*.example.com', 'example.com']),
            (d) => expect(d.addedNetworkDomains, ['example.com']),
          ),
          (
            'a deeper host is not covered by a single-label wildcard',
            () => _manifest(network: ['*.example.com']),
            () => _manifest(network: ['*.example.com', 'a.b.example.com']),
            (d) => expect(d.addedNetworkDomains, ['a.b.example.com']),
          ),
          (
            'a deeper wildcard is not covered by a shallower one',
            () => _manifest(network: ['*.example.com']),
            () => _manifest(network: ['*.example.com', '*.b.example.com']),
            (d) => expect(d.addedNetworkDomains, ['*.b.example.com']),
          ),
          (
            'added capability',
            _manifest,
            () => _manifest(caps: ['search', 'source']),
            (d) {
              expect(d.addedCapabilities, [PluginCapability.source]);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'removed capability only',
            () => _manifest(caps: ['search', 'metadata']),
            _manifest,
            (d) {
              expect(d.removedCapabilities, [PluginCapability.metadata]);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'added sign-in domain',
            () => _manifest(
              caps: ['account', 'search'],
              network: ['*.mockstore.test'],
              signIn: ['login.mockstore.test'],
            ),
            () => _manifest(
              caps: ['account', 'search'],
              network: ['*.mockstore.test'],
              signIn: ['login.mockstore.test', 'sso.mockstore.test'],
            ),
            (d) {
              expect(d.addedNetworkDomains, isEmpty);
              expect(d.addedSignInDomains, ['sso.mockstore.test']);
              expect(d.signInDomainsChanged, isTrue);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'removed sign-in domain only',
            () => _manifest(
              caps: ['account', 'search'],
              network: ['*.mockstore.test'],
              signIn: ['login.mockstore.test', 'sso.mockstore.test'],
            ),
            () => _manifest(
              caps: ['account', 'search'],
              network: ['*.mockstore.test'],
              signIn: ['login.mockstore.test'],
            ),
            (d) {
              expect(d.removedSignInDomains, ['sso.mockstore.test']);
              expect(d.signInDomainsChanged, isTrue);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'secure storage gained',
            _manifest,
            () => _manifest(secureStorage: true),
            (d) {
              expect(d.secureStorageGained, isTrue);
              expect(d.requiresConsent, isTrue);
            },
          ),
          (
            'secure storage lost',
            () => _manifest(secureStorage: true),
            _manifest,
            (d) {
              expect(d.secureStorageLost, isTrue);
              expect(d.requiresConsent, isFalse);
            },
          ),
          (
            'API minor raised is reported, not a permission',
            _manifest,
            () => _manifest(apiVersion: '1.1'),
            (d) {
              expect(d.apiVersionAfter, const ApiVersion(1, 1));
              expect(d.requiresConsent, isFalse);
            },
          ),
        ];
    for (final (name, before, after, check) in table) {
      test(name, () => check(_diff(before(), after())));
    }

    test('trust lowered from first-party needs consent; a signer change '
        'alone does not', () {
      final m = _manifest();
      final lowered = _diff(m, m, trustA: TrustLevel.firstParty, signerB: 'k2');
      expect(lowered.trustLowered, isTrue);
      expect(lowered.signerChanged, isTrue);
      expect(lowered.requiresConsent, isTrue);
      final rotated = _diff(m, m, signerB: 'k2');
      expect(rotated.signerChanged, isTrue);
      expect(rotated.isEmpty, isFalse);
      expect(rotated.requiresConsent, isFalse);
      final raised = _diff(m, m, trustB: TrustLevel.firstParty);
      expect(raised.requiresConsent, isFalse);
    });

    test('the diff is immutable', () {
      final d = _diff(_manifest(), _manifest(caps: ['search', 'source']));
      expect(
        () => d.addedCapabilities.add(PluginCapability.texts),
        throwsUnsupportedError,
      );
      expect(() => d.addedNetworkDomains.add('x'), throwsUnsupportedError);
    });

    group('properties', () {
      const domainPool = [
        'a.example.com',
        'b.example.com',
        '*.example.com',
        'example.com',
        '*.b.example.com',
        'x.other.org',
        '*.other.org',
        'librivox.org',
        '*',
      ];
      const hosts = [
        'a.example.com',
        'b.example.com',
        'c.example.com',
        'example.com',
        'z.b.example.com',
        'deep.a.example.com',
        'x.other.org',
        'y.other.org',
        'other.org',
        'librivox.org',
        'unrelated.net',
      ];
      const capPool = ['search', 'source', 'metadata', 'texts'];

      /// A random valid manifest, or null when the draw is not valid.
      PluginManifest? draw(Random r) {
        final network = [
          for (final d in domainPool)
            if (r.nextBool()) d,
        ];
        final caps = [
          for (final c in capPool)
            if (r.nextBool()) c,
        ];
        if (caps.isEmpty) caps.add('search');
        List<String>? signIn;
        if (r.nextBool()) {
          final allow = DomainAllowlist.parse(network, allowAnyHost: true);
          final options = [
            for (final h in hosts)
              if (allow.allowsHost(h)) h,
          ];
          if (options.isNotEmpty) {
            caps.add('account');
            signIn = [
              for (final h in options)
                if (r.nextBool()) h,
            ];
            if (signIn.isEmpty) signIn.add(options.first);
          }
        }
        final json = PluginPackageFixture.valid().withManifest({
          'apiVersion': '1.3',
          'capabilities': caps,
          'permissions': {
            'network': network,
            'signIn': ?signIn,
            'secureStorage': caps.contains('account') || r.nextBool(),
          },
        }).manifestJson();
        return validateManifest(json).manifest;
      }

      test('diff(a, a) is empty; every host the new version reaches and '
          'the old did not is under an added pattern; removals alone never '
          'need consent', () {
        final r = Random(506);
        var checked = 0;
        for (var i = 0; i < 4000 && checked < 600; i++) {
          final a = draw(r);
          final b = draw(r);
          if (a == null || b == null) continue;
          checked++;
          final same = _diff(a, a);
          expect(same.isEmpty, isTrue, reason: '$a');
          expect(same.requiresConsent, isFalse);

          final d = _diff(a, b);
          final oldAllow = DomainAllowlist.fromManifest(a);
          final newAllow = DomainAllowlist.fromManifest(b);
          final added = [
            for (final p in d.addedNetworkDomains)
              DomainPattern.parse(p, allowAnyHost: true),
          ];
          final removed = [
            for (final p in d.removedNetworkDomains)
              DomainPattern.parse(p, allowAnyHost: true),
          ];
          for (final h in hosts) {
            if (newAllow.allowsHost(h) && !oldAllow.allowsHost(h)) {
              expect(
                added.any((p) => p.matches(h)),
                isTrue,
                reason: '$h newly reachable: ${d.addedNetworkDomains}',
              );
            }
            if (oldAllow.allowsHost(h) && !newAllow.allowsHost(h)) {
              expect(
                removed.any((p) => p.matches(h)),
                isTrue,
                reason: '$h no longer reachable',
              );
            }
          }
          // Each added pattern really reaches something new: it is not
          // covered by an old pattern.
          for (final p in added) {
            if (p.isAnyHost) {
              expect(oldAllow.allowsAnyHost, isFalse);
            } else if (!p.isWildcard) {
              expect(oldAllow.allowsHost(p.host), isFalse);
            }
          }
          final newCaps = b.capabilities.toSet().difference(
            a.capabilities.toSet(),
          );
          expect(d.addedCapabilities.toSet(), newCaps);
          final newSignIn = b.permissions.signInDomains.toSet().difference(
            a.permissions.signInDomains.toSet(),
          );
          expect(d.addedSignInDomains.toSet(), newSignIn);
          final gainsAnything =
              newCaps.isNotEmpty ||
              newSignIn.isNotEmpty ||
              d.addedNetworkDomains.isNotEmpty ||
              (b.permissions.secureStorage && !a.permissions.secureStorage);
          expect(d.requiresConsent, gainsAnything);

          // The reverse direction swaps additions and removals.
          final back = _diff(b, a);
          expect(back.addedCapabilities.toSet(), d.removedCapabilities.toSet());
          expect(
            back.removedNetworkDomains.toSet(),
            d.addedNetworkDomains.toSet(),
          );
          expect(
            back.addedSignInDomains.toSet(),
            d.removedSignInDomains.toSet(),
          );
        }
        expect(checked, greaterThan(300));
      });
    });
  });

  // -------------------------------------------------------------------------
  group('update path', () {
    late Directory tmp;
    late Directory root;
    late LibraryDatabase db;
    late DateTime now;

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('golpo-update-');
      root = Directory('${tmp.path}/root')..createSync();
      db = await _openDb();
      now = DateTime.utc(2026, 12, 10, 9);
    });

    tearDown(() async {
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    TrustStore trustStore({
      LibraryDatabase? on,
      FirstPartyKeys? keys,
      KeyRevocationCheck? isRevoked,
    }) => TrustStore(
      on ?? db,
      firstParty: keys ?? _firstParty,
      clock: () => now,
      isRevoked: isRevoked,
    );

    PluginUpdater updater({
      LibraryDatabase? on,
      Directory? at,
      FirstPartyKeys? keys,
      KeyRevocationCheck? isRevoked,
      List<PluginUpdateHook> hooks = const [],
      UpdateStageObserver? onStage,
      Duration consentTimeout = const Duration(minutes: 1),
      bool storeSafe = false,
    }) => PluginUpdater(
      db: on ?? db,
      trustStore: trustStore(on: on, keys: keys, isRevoked: isRevoked),
      root: at ?? root,
      storeSafe: storeSafe,
      clock: () => now,
      consentTimeout: consentTimeout,
      hooks: hooks,
      onStage: onStage,
    );

    InstalledPluginStore records([LibraryDatabase? on]) =>
        InstalledPluginStore(on ?? db);

    /// Installs [bytes] as a fresh install and returns the record.
    Future<InstalledPlugin> installFirst(
      List<int> bytes, {
      PluginUpdater? using,
    }) async {
      final outcome = await (using ?? updater()).installer.install(
        PackageBytesSource(bytes, name: 'first.golpo'),
        consent: _accept,
      );
      expect(outcome, isA<Installed>());
      return (outcome as Installed).plugin;
    }

    /// The same-id install of [bytes] from a file.
    Future<InstallOutcome> installSameId(
      List<int> bytes, {
      PluginUpdater? using,
      ConsentHook consent = _accept,
      InstallCancellation? cancellation,
    }) => (using ?? updater()).installer.install(
      PackageBytesSource(bytes, name: 'again.golpo'),
      consent: consent,
      cancellation: cancellation,
    );

    /// An update of [_id] found by an update check.
    Future<InstallOutcome> updateFromLink(
      List<int> bytes, {
      PluginUpdater? using,
      ConsentHook consent = _accept,
      List<List<int>>? rotation,
      InstallCancellation? cancellation,
      UpdateTrigger trigger = UpdateTrigger.updateCheck,
      String pluginId = _id,
    }) {
      final InstallSource link = _LinkSource(
        bytes,
        kind: trigger == UpdateTrigger.bundled
            ? InstallSourceKind.bundled
            : InstallSourceKind.repo,
      );
      return (using ?? updater()).update(
        pluginId,
        rotation == null ? link : WithRotationStatements(link, rotation),
        consent: consent,
        trigger: trigger,
        cancellation: cancellation,
      );
    }

    /// The installed plugin is [version], its files are intact and are the
    /// only version directory.
    Future<InstalledPlugin> expectInstalled(
      String version, {
      LibraryDatabase? on,
      Directory? at,
    }) async {
      final layout = InstallLayout(at ?? root);
      final record = await records(on).byId(_id);
      expect(record, isNotNull);
      expect(record!.version, version);
      expect(
        await records(on).checkFiles(record, layout),
        isA<InstalledFilesIntact>(),
      );
      final versions = layout
          .pluginDir(_id)
          .listSync()
          .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
          .toList();
      expect(versions, [version]);
      return record;
    }

    Future<void> seedData() async {
      await db.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        'VALUES (?, ?, ?, ?)',
        [_id, 'token', '"abc"', 10],
      );
      await db.customStatement(
        'INSERT INTO plugin_cookies (plugin_id, domain, path, name, value, '
        'host_only, secure, http_only, same_site, session, expires_us, '
        'created_us, last_access_us, size_bytes) '
        'VALUES (?, ?, ?, ?, ?, 1, 1, 1, NULL, 0, 1, 1, 1, 10)',
        [_id, 'librivox.org', '/', 'sid', 'v'],
      );
    }

    Future<List<String>> dataRows() async => [
      for (final t in ['plugin_kv', 'plugin_cookies'])
        for (final r
            in await db
                .customSelect(
                  'SELECT * FROM "$t" WHERE plugin_id = ?',
                  variables: [const Variable<String>(_id)],
                )
                .get())
          '$t ${r.data}',
    ];

    group('no permission change', () {
      test('an update check applies it without consent: new files, row and '
          'pin, old directory removed, data kept', () async {
        final old = await installFirst(await _pkg(_pub));
        await seedData();
        final data = await dataRows();
        final pinBefore = await trustStore().pinFor(_id);

        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0'),
          consent: _mustNotAsk,
        );

        expect(outcome, isA<Updated>());
        final updated = outcome as Updated;
        expect(updated.consentAsked, isFalse);
        expect(updated.diff.isEmpty, isTrue);
        expect(updated.previous.version, '1.2.0');
        expect(updated.previousFilesRemoved, isTrue);
        expect(updated.failedHooks, isEmpty);
        final record = await expectInstalled('1.3.0');
        expect(record.bundleSha256, isNot(old.bundleSha256));
        expect(record.signerKeyId, _pub.keyId);
        expect(record.sourceKind, InstallSourceKind.repo);
        expect(record.enabled, isTrue);
        final pin = await trustStore().pinFor(_id);
        expect(pin!.key, _pub.key);
        expect(pin.revision, pinBefore!.revision + 1);
        expect(await dataRows(), data, reason: 'data and sign-in kept');
        expect(Directory('${root.path}/staging').listSync(), isEmpty);
        expect((await updater().installer.recover()).isClean, isTrue);
      });

      test('a newer bundled version replaces the installed one without '
          'asking (Newer bundled version after an app update)', () async {
        await installFirst(await _pkg(_fp));
        await seedData();
        final data = await dataRows();
        final outcome = await updateFromLink(
          await _pkg(_fp, version: '1.3.0'),
          trigger: UpdateTrigger.bundled,
          consent: _mustNotAsk,
        );
        expect(outcome, isA<Updated>());
        final record = await expectInstalled('1.3.0');
        expect(record.trust, TrustLevel.firstParty);
        expect(record.sourceKind, InstallSourceKind.bundled);
        expect(await dataRows(), data);
      });

      test('a same-id install is shown as an update of the installed plugin '
          '(Same key for an installed id)', () async {
        await installFirst(await _pkg(_pub));
        ConsentRequest? asked;
        final outcome = await installSameId(
          await _pkg(_pub, version: '1.3.0'),
          consent: (r) async {
            asked = r;
            return ConsentDecision.accept;
          },
        );
        expect(outcome, isA<Updated>());
        expect((outcome as Updated).consentAsked, isTrue);
        expect(asked!.update, isNotNull);
        expect(asked!.update!.installedVersion, '1.2.0');
        expect(asked!.update!.fullConsent, isFalse);
        expect(asked!.update!.diff.isEmpty, isTrue);
        expect(asked!.version, '1.3.0');
        await expectInstalled('1.3.0');
      });

      test('a disabled plugin stays disabled', () async {
        await installFirst(await _pkg(_pub));
        await db.customStatement(
          'UPDATE plugin_installs SET enabled = 0 WHERE plugin_id = ?',
          [_id],
        );
        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0'),
        );
        expect(outcome, isA<Updated>());
        expect((await expectInstalled('1.3.0')).enabled, isFalse);
      });
    });

    group('re-consent', () {
      late InstallState before;

      Future<Uint8List> widened() => _pkg(
        _pub,
        version: '1.3.0',
        network: ['librivox.org', 'analytics.example.com'],
      );

      setUp(() async {
        await installFirst(await _pkg(_pub));
        await seedData();
        before = await InstallState.capture(root, db);
      });

      test('an added domain is shown and the old version stays installed '
          'until approved (Update adds a domain)', () async {
        ConsentRequest? asked;
        final outcome = await updateFromLink(
          await widened(),
          consent: (r) async {
            asked = r;
            // Nothing changed while the user decides: the old version is
            // installed, intact and the only one.
            await expectInstalled('1.2.0');
            expect(await records().byId(_id), isNotNull);
            return ConsentDecision.accept;
          },
        );
        expect(outcome, isA<Updated>());
        final d = asked!.update!.diff;
        expect(d.addedNetworkDomains, ['analytics.example.com']);
        expect(d.requiresConsent, isTrue);
        expect(asked!.update!.fullConsent, isFalse);
        expect(asked!.networkDomains, contains('analytics.example.com'));
        await expectInstalled('1.3.0');
      });

      final cancels = <(String, InstallCancelReason)>[
        ('decline', InstallCancelReason.declined),
        ('throw', InstallCancelReason.consentFailed),
        ('timeout', InstallCancelReason.timedOut),
        ('cancel', InstallCancelReason.cancelled),
      ];
      for (final (how, reason) in cancels) {
        test('$how leaves the old version intact and no residue', () async {
          final cancellation = InstallCancellation();
          final outcome = await updateFromLink(
            await widened(),
            using: updater(consentTimeout: const Duration(milliseconds: 50)),
            cancellation: cancellation,
            consent: (r) {
              switch (how) {
                case 'decline':
                  return Future.value(ConsentDecision.decline);
                case 'throw':
                  throw StateError('screen failed');
                case 'cancel':
                  cancellation.cancel();
              }
              return Completer<ConsentDecision>().future;
            },
          );
          expect(outcome, isA<InstallCancelled>());
          expect((outcome as InstallCancelled).reason, reason);
          await expectNoResidue(root, db, before);
          await expectInstalled('1.2.0');
          expect((await updater().installer.recover()).isClean, isTrue);
        });
      }

      test('a same-id install declined leaves no residue', () async {
        final outcome = await installSameId(
          await widened(),
          consent: (_) async => ConsentDecision.decline,
        );
        expect(outcome, isA<InstallCancelled>());
        await expectNoResidue(root, db, before);
      });

      test('an added sign-in domain needs consent', () async {
        // Reinstall as an account plugin first.
        final u = updater();
        expect(
          await updateFromLink(
            await _pkg(
              _pub,
              version: '1.3.0',
              caps: ['account', 'search'],
              network: ['librivox.org', '*.mockstore.test'],
              signIn: ['login.mockstore.test'],
            ),
            using: u,
          ),
          isA<Updated>(),
        );
        ConsentRequest? asked;
        final outcome = await updateFromLink(
          await _pkg(
            _pub,
            version: '1.4.0',
            caps: ['account', 'search'],
            network: ['librivox.org', '*.mockstore.test'],
            signIn: ['login.mockstore.test', 'sso.mockstore.test'],
          ),
          using: u,
          consent: (r) async {
            asked = r;
            return ConsentDecision.accept;
          },
        );
        expect(outcome, isA<Updated>());
        expect(asked!.update!.diff.addedSignInDomains, ['sso.mockstore.test']);
        expect(asked!.update!.diff.addedNetworkDomains, isEmpty);
        expect((outcome as Updated).diff.signInDomainsChanged, isTrue);
      });

      test('removals alone apply without consent', () async {
        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0', secureStorage: false),
          consent: _mustNotAsk,
        );
        expect(outcome, isA<Updated>());
        expect((outcome as Updated).diff.secureStorageLost, isTrue);
      });
    });

    group('pin outcomes', () {
      late InstallState before;

      Future<void> refusedWithoutResidue(
        InstallOutcome outcome,
        String message,
      ) async {
        expect(outcome, isA<InstallRefused>());
        expect((outcome as InstallRefused).userMessage, message);
        await expectNoResidue(root, db, before);
        await expectInstalled('1.2.0');
      }

      group('signed installed plugin', () {
        setUp(() async {
          await installFirst(await _pkg(_pub));
          await seedData();
          before = await InstallState.capture(root, db);
        });

        test('Unsigned package with the id of a signed plugin', () async {
          final outcome = await installSameId(
            await _pkg(null, version: '1.3.0'),
            consent: _mustNotAsk,
          );
          expect(outcome, isA<PublisherRefused>());
          await refusedWithoutResidue(
            outcome,
            'This plugin is already installed from a different publisher',
          );
        });

        test('Unsigned release of a signed plugin', () async {
          final outcome = await updateFromLink(
            await _pkg(null, version: '1.3.0'),
            consent: _mustNotAsk,
          );
          expect(outcome, isA<UpdateRefused>());
          expect(
            (outcome as UpdateRefused).reason,
            UpdateRefusal.unsignedRelease,
          );
          await refusedWithoutResidue(
            outcome,
            "This update is not signed by the plugin's publisher",
          );
        });

        test('Different key for an installed id', () async {
          final outcome = await installSameId(
            await _pkg(_other, version: '1.3.0'),
            consent: _mustNotAsk,
          );
          await refusedWithoutResidue(
            outcome,
            'This update is from a different publisher',
          );
        });

        test('Signed plugin update with a different key', () async {
          final outcome = await updateFromLink(
            await _pkg(_other, version: '1.3.0'),
            consent: _mustNotAsk,
          );
          expect(
            (outcome as UpdateRefused).reason,
            UpdateRefusal.differentPublisher,
          );
          await refusedWithoutResidue(
            outcome,
            'This update is from a different publisher',
          );
        });

        test('a rotation statement signed by another key than the pinned '
            'one does not help', () async {
          final outcome = await updateFromLink(
            await _pkg(_other, version: '1.3.0'),
            rotation: [await _rotation(_k3, to: _other.keyId)],
            consent: _mustNotAsk,
          );
          expect(
            (outcome as UpdateRefused).reason,
            UpdateRefusal.differentPublisher,
          );
          await refusedWithoutResidue(
            outcome,
            'This update is from a different publisher',
          );
        });

        test('a valid rotation is accepted and moves the pin; data is '
            'kept', () async {
          final data = await dataRows();
          final outcome = await updateFromLink(
            await _pkg(_k3, version: '1.3.0'),
            rotation: [await _rotation(_pub, to: _k3.keyId)],
            consent: _mustNotAsk,
          );
          expect(outcome, isA<Updated>());
          final d = (outcome as Updated).diff;
          expect(d.signerChanged, isTrue);
          expect(d.requiresConsent, isFalse);
          final record = await expectInstalled('1.3.0');
          expect(record.signerKeyId, _k3.keyId);
          final pin = await trustStore().pinFor(_id);
          expect(pin!.key, _k3.key);
          expect(pin.sequence, 1);
          expect(pin.retiredKeyIds, contains(_pub.keyId));
          expect(await dataRows(), data);
          // The retired key can never sign an update again.
          final back = await updateFromLink(
            await _pkg(_pub, version: '1.4.0'),
            consent: _mustNotAsk,
          );
          expect(
            (back as UpdateRefused).reason,
            UpdateRefusal.differentPublisher,
          );
        });

        test('a rotation through a same-id file install', () async {
          final outcome = await updater().installer.install(
            WithRotationStatements(
              PackageBytesSource(await _pkg(_k3, version: '1.3.0')),
              [await _rotation(_pub, to: _k3.keyId)],
            ),
            consent: _accept,
          );
          expect(outcome, isA<Updated>());
          expect((await trustStore().pinFor(_id))!.key, _k3.key);
        });

        test('a revoked signer is refused', () async {
          final outcome = await updateFromLink(
            await _pkg(_pub, version: '1.3.0'),
            using: updater(isRevoked: (k) => k == _pub.keyId),
            consent: _mustNotAsk,
          );
          expect(
            (outcome as UpdateRefused).reason,
            UpdateRefusal.revokedPublisher,
          );
          await expectNoResidue(root, db, before);
        });

        test('Version downgrade refused', () async {
          final outcome = await updateFromLink(
            await _pkg(_pub, version: '1.1.0'),
            consent: _mustNotAsk,
          );
          expect((outcome as UpdateRefused).reason, UpdateRefusal.downgrade);
          await refusedWithoutResidue(
            outcome,
            'This update is older than the installed version',
          );
        });

        test('a downgrade through a same-id install is refused', () async {
          final outcome = await installSameId(
            await _pkg(_pub, version: '1.0.0'),
            consent: _mustNotAsk,
          );
          expect((outcome as UpdateRefused).reason, UpdateRefusal.downgrade);
          await expectNoResidue(root, db, before);
        });

        test('the same version with other content is refused', () async {
          final outcome = await installSameId(
            await _pkg(_pub, bundle: _bundle('changed')),
            consent: _mustNotAsk,
          );
          expect((outcome as UpdateRefused).reason, UpdateRefusal.sameVersion);
          await refusedWithoutResidue(
            outcome,
            'This version of the plugin is already installed',
          );
        });

        test('other build metadata is the same version', () async {
          final outcome = await installSameId(
            await _pkg(_pub, version: '1.2.0+2'),
            consent: _mustNotAsk,
          );
          expect((outcome as UpdateRefused).reason, UpdateRefusal.sameVersion);
          await expectNoResidue(root, db, before);
        });

        test('a pre-release of the next version is an update', () async {
          final outcome = await installSameId(
            await _pkg(_pub, version: '1.3.0-beta.1'),
          );
          expect(outcome, isA<Updated>());
          await expectInstalled('1.3.0-beta.1');
          expect(
            await installSameId(await _pkg(_pub, version: '1.3.0')),
            isA<Updated>(),
          );
          await expectInstalled('1.3.0');
        });

        test('an update of one plugin never installs or updates '
            'another', () async {
          final other = await updateFromLink(
            await _pkg(_pub, id: 'org.example.other', version: '9.0.0'),
            consent: _mustNotAsk,
          );
          expect((other as UpdateRefused).reason, UpdateRefusal.otherPlugin);
          await expectNoResidue(root, db, before);

          // The other id installed: still not updated by A's update.
          await installFirst(
            await _pkg(_pub, id: 'org.example.other', version: '1.0.0'),
          );
          final again = await updateFromLink(
            await _pkg(_pub, id: 'org.example.other', version: '9.0.0'),
            consent: _mustNotAsk,
          );
          expect((again as UpdateRefused).reason, UpdateRefusal.otherPlugin);
          expect((await records().byId('org.example.other'))!.version, '1.0.0');
          await expectInstalled('1.2.0');
        });

        test(
          'an update of a plugin that is not installed is refused',
          () async {
            final outcome = await updateFromLink(
              await _pkg(_pub, id: 'org.example.missing', version: '1.0.0'),
              pluginId: 'org.example.missing',
              consent: _mustNotAsk,
            );
            expect(
              (outcome as UpdateRefused).reason,
              UpdateRefusal.notInstalled,
            );
            await expectNoResidue(root, db, before);
          },
        );

        test('App Store-safe mode allows only bundled updates', () async {
          final outcome = await updateFromLink(
            await _pkg(_pub, version: '1.3.0'),
            using: updater(storeSafe: true),
            consent: _mustNotAsk,
          );
          expect(outcome, isA<SourceNotAllowed>());
          await expectNoResidue(root, db, before);
        });
      });

      group('unsigned installed plugin', () {
        setUp(() async {
          await installFirst(await _pkg(null));
          await seedData();
          before = await InstallState.capture(root, db);
        });

        test('Unsigned plugin update: full consent with the same-author '
            'warning; data kept after it', () async {
          final data = await dataRows();
          ConsentRequest? asked;
          final outcome = await updateFromLink(
            await _pkg(null, version: '1.3.0'),
            consent: (r) async {
              asked = r;
              return ConsentDecision.accept;
            },
          );
          expect(outcome, isA<Updated>());
          expect(asked!.update!.fullConsent, isTrue);
          expect(
            UpdateConsentDetails.sameAuthorWarning,
            'Golpo cannot confirm this update is from the same author',
          );
          expect(asked!.requiresRiskAcknowledgement, isTrue);
          expect(asked!.update!.diff.isEmpty, isTrue);
          await expectInstalled('1.3.0');
          expect(await dataRows(), data);
          expect((await trustStore().pinFor(_id))!.isUnsigned, isTrue);
        });

        test('declining it leaves everything as it was', () async {
          final outcome = await updateFromLink(
            await _pkg(null, version: '1.3.0'),
            consent: (_) async => ConsentDecision.decline,
          );
          expect(outcome, isA<InstallCancelled>());
          await expectNoResidue(root, db, before);
        });

        test('a signed package replacing it needs full consent and pins the '
            'key', () async {
          final data = await dataRows();
          ConsentRequest? asked;
          final outcome = await installSameId(
            await _pkg(_pub, version: '1.3.0'),
            consent: (r) async {
              asked = r;
              return ConsentDecision.accept;
            },
          );
          expect(outcome, isA<Updated>());
          expect(asked!.update!.fullConsent, isTrue);
          expect((await trustStore().pinFor(_id))!.key, _pub.key);
          expect((await expectInstalled('1.3.0')).signerKeyId, _pub.keyId);
          expect(await dataRows(), data);
        });
      });

      group('first-party installed plugin', () {
        setUp(() async {
          await installFirst(await _pkg(_fp));
          before = await InstallState.capture(root, db);
        });

        test('a successor first-party key shipped by the app is '
            'accepted', () async {
          final keys = FirstPartyKeys.of([
            _fp.key,
            _fp2.key,
          ], productBuild: false);
          final outcome = await updateFromLink(
            await _pkg(_fp2, version: '1.3.0'),
            using: updater(keys: keys),
            trigger: UpdateTrigger.bundled,
            consent: _mustNotAsk,
          );
          expect(outcome, isA<Updated>());
          final record = await expectInstalled('1.3.0');
          expect(record.trust, TrustLevel.firstParty);
          expect((await trustStore(keys: keys).pinFor(_id))!.key, _fp2.key);
        });

        test('a rotation to a key Golpo does not ship lowers the trust and '
            'needs consent', () async {
          ConsentRequest? asked;
          final outcome = await updateFromLink(
            await _pkg(_k3, version: '1.3.0'),
            rotation: [await _rotation(_fp, to: _k3.keyId)],
            consent: (r) async {
              asked = r;
              return ConsentDecision.decline;
            },
          );
          expect(outcome, isA<InstallCancelled>());
          expect(asked!.update!.diff.trustLowered, isTrue);
          expect(asked!.trust, TrustLevel.unverified);
          await expectNoResidue(root, db, before);
        });
      });
    });

    group('hooks and the running runtime', () {
      test('hooks see the event after commit, run in order, and a failing '
          'one does not undo the update', () async {
        await installFirst(await _pkg(_pub));
        final seen = <String>[];
        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0'),
          using: updater(
            hooks: [
              PluginUpdateHook('first', (e) async {
                seen.add('first ${e.previous.version}->${e.plugin.version}');
                // Committed, and the old files still exist for a runtime
                // that is finishing a call.
                expect((await records().byId(_id))!.version, '1.3.0');
                expect(
                  Directory(e.previous.directory(InstallLayout(root)).path)
                      .existsSync(),
                  isTrue,
                );
                expect(e.bundle.bundlePath, contains('/1.3.0/'));
              }),
              PluginUpdateHook('broken', (_) async => throw StateError('x')),
              PluginUpdateHook('last', (e) async => seen.add('last')),
            ],
          ),
        );
        expect(outcome, isA<Updated>());
        expect(seen, ['first 1.2.0->1.3.0', 'last']);
        expect((outcome as Updated).failedHooks, ['broken']);
        await expectInstalled('1.3.0');
      });

      test('the scheduler runs the new version after the update', () async {
        final scheduler = PluginScheduler();
        addTearDown(scheduler.dispose);
        final layout = InstallLayout(root);
        final old = await installFirst(await _pkg(_pub, bundle: _bundle('v1')));
        await scheduler.register(old.toBundle(layout));
        expect(await scheduler.call(_id, 'search', args: ['q', 1]), ['v1']);

        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0', bundle: _bundle('v2')),
          using: updater(hooks: [PluginUpdateHook.replaceRuntime(scheduler)]),
        );
        expect(outcome, isA<Updated>());
        expect((outcome as Updated).failedHooks, isEmpty);
        expect(await scheduler.call(_id, 'search', args: ['q', 1]), ['v2']);
        await expectInstalled('1.3.0');
      });

      test('a disabled (unregistered) plugin is not registered by the '
          'update', () async {
        final scheduler = PluginScheduler();
        addTearDown(scheduler.dispose);
        await installFirst(await _pkg(_pub));
        final outcome = await updateFromLink(
          await _pkg(_pub, version: '1.3.0'),
          using: updater(hooks: [PluginUpdateHook.replaceRuntime(scheduler)]),
        );
        expect((outcome as Updated).failedHooks, isEmpty);
        expect(scheduler.pluginIds, isEmpty);
      });
    });

    group('races', () {
      test('two updates of one id: exactly one wins', () async {
        await installFirst(await _pkg(_pub));
        final gate = Completer<void>();
        var waiting = 0;
        final bothAsked = Completer<void>();
        Future<ConsentDecision> held(ConsentRequest _) async {
          if (++waiting == 2) bothAsked.complete();
          await gate.future;
          return ConsentDecision.accept;
        }

        final u = updater();
        final a = installSameId(
          await _pkg(_pub, version: '1.3.0'),
          using: u,
          consent: held,
        );
        final b = installSameId(
          await _pkg(_pub, version: '1.4.0'),
          using: u,
          consent: held,
        );
        await bothAsked.future;
        gate.complete();
        final results = await Future.wait([a, b]);
        expect(results.whereType<Updated>(), hasLength(1));
        expect(results.whereType<InstallConflict>(), hasLength(1));
        final winner = results.whereType<Updated>().single.plugin.version;
        await expectInstalled(winner);
        expect(Directory('${root.path}/staging').listSync(), isEmpty);
        expect((await u.installer.recover()).isClean, isTrue);
      });

      test('an update racing a removal gets a conflict and leaves no new '
          'files', () async {
        await installFirst(await _pkg(_pub));
        final u = updater();
        final outcome = await installSameId(
          await _pkg(_pub, version: '1.3.0'),
          using: u,
          consent: (_) async {
            await u.installer.underRootLock(() async {
              await db.customStatement(
                'DELETE FROM plugin_installs WHERE plugin_id = ?',
                [_id],
              );
              await u.trustStore.removePin(_id);
            });
            return ConsentDecision.accept;
          },
        );
        expect(outcome, isA<InstallConflict>());
        final dir = InstallLayout(root).pluginDir(_id);
        expect(Directory('${dir.path}/1.3.0').existsSync(), isFalse);
        expect(await records().byId(_id), isNull);
      });

      test('a pin changed meanwhile rolls back the row too', () async {
        await installFirst(await _pkg(_pub));
        final store = trustStore();
        final outcome = await installSameId(
          await _pkg(_pub, version: '1.3.0'),
          consent: (_) async {
            await store.commit(
              await store.evaluate(pluginId: _id, signer: _pub.key)
                  as PinAccepted,
            );
            return ConsentDecision.accept;
          },
        );
        expect(outcome, isA<InstallConflict>());
        await expectInstalled('1.2.0');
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

      /// Runs an update that "crashes" (hangs forever) when it reaches
      /// [stage], copies the disk state at that instant, and returns a
      /// fresh updater over the copy, as after a restart.
      Future<(PluginUpdater, LibraryDatabase, Directory)> crashAt(
        UpdateStage stage,
      ) async {
        await installFirst(await _pkg(_pub), using: updater(on: fileDb));
        final reached = Completer<void>();
        final crashing = updater(
          on: fileDb,
          onStage: (s) async {
            if (s == stage) {
              reached.complete();
              await Completer<void>().future;
            }
          },
        );
        unawaited(
          updateFromLink(
            await _pkg(_pub, version: '1.3.0'),
            using: crashing,
            consent: _accept,
          ),
        );
        await reached.future;
        final copyRoot = Directory('${tmp.path}/after-crash');
        _copyTree(root, copyRoot);
        final copyDbFile = dbFile.copySync('${tmp.path}/after-crash.sqlite');
        final restarted = LibraryDatabase(NativeDatabase(copyDbFile));
        addTearDown(restarted.close);
        return (updater(on: restarted, at: copyRoot), restarted, copyRoot);
      }

      for (final (stage, survivor) in [
        (UpdateStage.checking, '1.2.0'),
        (UpdateStage.committing, '1.2.0'),
        (UpdateStage.filesPlaced, '1.2.0'),
        (UpdateStage.recorded, '1.3.0'),
        (UpdateStage.hooksRun, '1.3.0'),
      ]) {
        test('a crash at ${stage.name} recovers to $survivor, intact and '
            'loadable', () async {
          final (recovering, restartedDb, copyRoot) = await crashAt(stage);
          final report = await recovering.installer.recover();
          expect(report.damaged, isEmpty);
          await expectInstalled(survivor, on: restartedDb, at: copyRoot);
          final pin = await recovering.trustStore.pinFor(_id);
          expect(pin!.key, _pub.key);
          expect((await recovering.installer.recover()).isClean, isTrue);
          // The recovered state accepts the update again (or is already
          // there).
          final again = await updateFromLink(
            await _pkg(_pub, version: '1.3.0'),
            using: recovering,
          );
          expect(
            again,
            survivor == '1.3.0' ? isA<UpdateRefused>() : isA<Updated>(),
          );
          await expectInstalled('1.3.0', on: restartedDb, at: copyRoot);
        });
      }
    });
  });
}
