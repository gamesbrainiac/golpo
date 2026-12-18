// Tests for App Store-safe mode (task 5.10 of add-plugin-runtime).
//
// Run twice: by default (no define: open build) and with the define, as
// `dart -DGOLPO_STORE_SAFE=true test --compiler source <file>` (`dart test`
// has no -D option of its own; tools/test.sh does both). Tests that depend on
// the build's setting branch on [golpoStoreSafe]; the rest hold in both.
// Every key here is a TEST ONLY key (tools/plugin-fixtures labels).
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/install_residue.dart';
import '../support/link_update_rig.dart' show FakeNetwork;
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _defineName = 'GOLPO_STORE_SAFE';

/// Kinds a store build may install from.
const _allowedInSafeMode = {InstallSourceKind.bundled};

/// Kinds a store build must refuse.
const _gatedInSafeMode = {
  InstallSourceKind.repo,
  InstallSourceKind.url,
  InstallSourceKind.file,
};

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

/// A source of [kind] that counts how often it is opened.
final class _KindSource implements InstallSource {
  _KindSource(this.kind, this.bytes);

  @override
  final InstallSourceKind kind;
  final List<int> bytes;
  var opened = 0;

  @override
  String get origin => 'source-${kind.wireName}';

  @override
  Stream<List<int>> open() {
    opened++;
    return Stream.value(bytes);
  }
}

Future<ConsentDecision> _accept(ConsentRequest _) async =>
    ConsentDecision.accept;

Future<ConsentDecision> _mustNotAsk(ConsentRequest r) async =>
    fail('consent must not be asked for $r');

/// The repository root: the nearest ancestor holding `openspec/config.yaml`.
Directory? _repoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/openspec/config.yaml').existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

void main() {
  late TestSigningKey fp; // TEST ONLY first-party key
  late TestSigningKey pub; // TEST ONLY publisher key
  late FirstPartyKeys firstParty;
  late Uint8List firstPartyPackage;
  late Uint8List publisherPackage;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    fp = await TestSigningKey.fromLabel(firstPartyLabel);
    pub = await TestSigningKey.fromLabel(pinnedLabel);
    firstParty = FirstPartyKeys.of([fp.key], productBuild: false);
    firstPartyPackage = buildZip(await signedPackageEntries(fp));
    publisherPackage = buildZip(await signedPackageEntries(pub));
  });

  late Directory tmp;
  late Directory root;
  late LibraryDatabase db;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-safe-mode-');
    root = Directory('${tmp.path}/root')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
  });

  tearDown(() async {
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  PluginInstaller installer({bool? storeSafe}) => PluginInstaller(
    db: db,
    trustStore: TrustStore(db, firstParty: firstParty),
    root: root,
    storeSafe: storeSafe,
  );

  group('the policy constant (${golpoStoreSafe ? 'store' : 'open'} build)', () {
    test('the define is read in exactly one place, under the agreed name', () {
      final readers = <String>[];
      final repo = _repoRoot();
      expect(repo, isNotNull, reason: 'repository root not found');
      final lib = Directory('${repo!.path}/packages/golpo_plugin_host/lib');
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        // Doc comments may name the define; only code reads it.
        final code = f
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('///'))
            .join('\n');
        if (code.contains("fromEnvironment('GOLPO_")) {
          readers.add(f.path.substring(lib.path.length + 1));
        }
      }
      expect(readers, ['src/policy.dart']);
      expect(
        File('${lib.path}/src/policy.dart').readAsStringSync(),
        contains(
          "const bool golpoStoreSafe = bool.fromEnvironment('$_defineName')",
        ),
      );
    });

    test('the define name matches the documentation and the flavours', () {
      final repo = _repoRoot();
      expect(repo, isNotNull, reason: 'repository root not found');
      final doc = File('${repo!.path}/docs/store-safe-mode.md');
      expect(doc.existsSync(), isTrue);
      expect(
        doc.readAsStringSync(),
        allOf(
          contains('--dart-define=$_defineName=true'),
          contains('--dart-define=$_defineName=false'),
        ),
      );
      // add-open-distribution's design states the define its flavours pass;
      // it can only be checked while that change is not yet archived.
      final design = File(
        '${repo.path}/openspec/changes/add-open-distribution/design.md',
      );
      if (design.existsSync()) {
        final names = RegExp(r'GOLPO_[A-Z_]*STORE[A-Z_]*')
            .allMatches(design.readAsStringSync())
            .map((m) => m.group(0))
            .toSet();
        expect(names, {_defineName});
      }
    });

    test('the constant is what the build says; null follows it', () {
      expect(golpoStoreSafe, const bool.fromEnvironment(_defineName));
      expect(resolveStoreSafe(null), golpoStoreSafe);
      expect(resolveStoreSafe(true), isTrue);
      expect(resolveStoreSafe(false), golpoStoreSafe);
    });

    test('a caller cannot relax a store build', () {
      if (!golpoStoreSafe) {
        markTestSkipped('open build: nothing to relax');
        return;
      }
      expect(installer(storeSafe: false).storeSafe, isTrue);
      expect(installer().storeSafe, isTrue);
      expect(
        isInstallSourceAllowed(InstallSourceKind.file, storeSafe: false),
        isFalse,
      );
      expect(isTrustAllowed(TrustLevel.unverified, storeSafe: false), isFalse);
    });

    test('an open build follows the caller', () {
      if (golpoStoreSafe) {
        markTestSkipped('store build: covered by the relax test');
        return;
      }
      expect(installer().storeSafe, isFalse);
      expect(installer(storeSafe: false).storeSafe, isFalse);
      expect(installer(storeSafe: true).storeSafe, isTrue);
      expect(isTrustAllowed(TrustLevel.unverified, storeSafe: false), isTrue);
    });
  });

  group('source kinds', () {
    test('every kind is explicitly gated or explicitly allowed', () {
      expect(_allowedInSafeMode.intersection(_gatedInSafeMode), isEmpty);
      expect(
        {..._allowedInSafeMode, ..._gatedInSafeMode},
        InstallSourceKind.values.toSet(),
        reason:
            'a new InstallSourceKind must be classified here and in '
            'isInstallSourceAllowed',
      );
      for (final kind in _allowedInSafeMode) {
        expect(isInstallSourceAllowed(kind, storeSafe: true), isTrue);
      }
      for (final kind in _gatedInSafeMode) {
        expect(isInstallSourceAllowed(kind, storeSafe: true), isFalse);
      }
    });

    test('the refusal text is the spec text', () {
      expect(
        const SourceNotAllowed(InstallSourceKind.file).userMessage,
        "Installing plugins from files isn't available in this version",
      );
      for (final kind in [InstallSourceKind.url, InstallSourceKind.repo]) {
        expect(
          SourceNotAllowed(kind).userMessage,
          "Installing plugins from links isn't available in this version",
        );
      }
    });

    for (final kind in InstallSourceKind.values) {
      if (_allowedInSafeMode.contains(kind)) continue;

      test(
        'safe mode refuses a ${kind.wireName} source before opening it',
        () async {
          final source = _KindSource(kind, firstPartyPackage);
          final before = await InstallState.capture(root, db);
          final outcome = await installer(storeSafe: true)
              .install(source, consent: _mustNotAsk);
          expect(outcome, isA<SourceNotAllowed>());
          expect((outcome as SourceNotAllowed).kind, kind);
          expect(source.opened, 0, reason: 'the source must not be read');
          expect(root.listSync(), isEmpty, reason: 'nothing is staged');
          await expectNoResidue(root, db, before);
        },
      );

      test('an open build installs from a ${kind.wireName} source', () async {
        if (golpoStoreSafe) {
          markTestSkipped('store build: ${kind.wireName} sources are refused');
          return;
        }
        final outcome = await installer().install(
          _KindSource(kind, firstPartyPackage),
          consent: _accept,
        );
        expect(outcome, isA<Installed>());
      });
    }

    test('a store build refuses every gated kind without being told', () async {
      if (!golpoStoreSafe) {
        markTestSkipped('open build: safe mode is only on when asked');
        return;
      }
      for (final kind in _gatedInSafeMode) {
        final source = _KindSource(kind, firstPartyPackage);
        final before = await InstallState.capture(root, db);
        final outcome = await installer(storeSafe: false)
            .install(source, consent: _mustNotAsk);
        expect(outcome, isA<SourceNotAllowed>(), reason: kind.wireName);
        expect(source.opened, 0);
        await expectNoResidue(root, db, before);
      }
    });
  });

  group('bundled sources in safe mode', () {
    test('a first-party bundled package still installs', () async {
      final outcome = await installer(storeSafe: true).install(
        _KindSource(InstallSourceKind.bundled, firstPartyPackage),
        consent: _accept,
      );
      final plugin = (outcome as Installed).plugin;
      expect(plugin.trust, TrustLevel.firstParty);
      expect(plugin.sourceKind, InstallSourceKind.bundled);
    });

    test('an unverified bundled package is refused', () async {
      final before = await InstallState.capture(root, db);
      final outcome = await installer(storeSafe: true).install(
        _KindSource(InstallSourceKind.bundled, publisherPackage),
        consent: _mustNotAsk,
      );
      expect(outcome, isA<TrustNotAllowed>());
      expect((outcome as TrustNotAllowed).trust, TrustLevel.unverified);
      await expectNoResidue(root, db, before);
    });

    test('trust: only first-party passes in safe mode', () {
      expect(isTrustAllowed(TrustLevel.firstParty, storeSafe: true), isTrue);
      expect(isTrustAllowed(TrustLevel.unverified, storeSafe: true), isFalse);
    });
  });

  group('repository install and link update checks (task 5.20)', () {
    test('the entry points start with the constant guard that compiles them '
        'out', () {
      final repo = _repoRoot();
      expect(repo, isNotNull, reason: 'repository root not found');
      final install =
          '${repo!.path}/packages/golpo_plugin_host/lib/src/install';
      String code(String name) =>
          File('$install/$name')
              .readAsLinesSync()
              .where((l) => !l.trimLeft().startsWith('///'))
              .join('\n');
      final guard = RegExp(r'if \(golpoStoreSafe\)');
      // checkAll, check and applyUpdate; latestReleaseIfChanged (the one
      // place the resolver makes a request).
      expect(
        guard.allMatches(code('link_updates.dart')).length,
        greaterThanOrEqualTo(3),
      );
      expect(
        guard.allMatches(code('repo_resolver.dart')).length,
        greaterThanOrEqualTo(1),
      );
    });

    test('a store build asks no update source and makes no request', () async {
      if (!golpoStoreSafe) {
        markTestSkipped('open build: update checks run');
        return;
      }
      final server = await FakeReleaseServer.start();
      addTearDown(server.close);
      // A plugin that carries a stored repository source, as an open-build
      // install would have left it.
      final installer0 = installer(storeSafe: true);
      final outcome = await installer0.install(
        _KindSource(InstallSourceKind.bundled, firstPartyPackage),
        consent: _accept,
      );
      final id = (outcome as Installed).plugin.pluginId;
      await db.customStatement(
        "UPDATE plugin_installs SET source_kind = 'repo', "
        "source_value = 'https://github.com/acme/store-plugin' "
        'WHERE plugin_id = ?',
        [id],
      );
      expect(
        (await installer0.installed.byId(id))!.updateSource,
        isNotNull,
        reason: 'the plugin has a stored update source',
      );
      final network = FakeNetwork();
      final checker = LinkUpdateChecker(
        updater: PluginUpdater(
          db: db,
          trustStore: TrustStore(db, firstParty: firstParty),
          root: root,
        ),
        db: db,
        fetcher: server.fetcher(),
        resolver: server.resolver(),
        network: network,
      );

      for (final trigger in UpdateCheckTrigger.values) {
        expect(await checker.checkAll(trigger: trigger), isEmpty);
        final one = await checker.check(id, trigger: trigger);
        expect(one, isA<CheckSkipped>());
        expect((one as CheckSkipped).reason, UpdateCheckSkip.notInThisBuild);
      }
      final apply = await checker.applyUpdate(id, consent: _mustNotAsk);
      expect(apply, isA<SourceNotAllowed>());
      await expectLater(
        server.resolver().latestRelease(
          RepositoryAddress.tryParse('https://github.com/acme/store-plugin')!,
        ),
        throwsA(isA<RepositoryLookupException>()),
      );

      expect(server.requests, isEmpty, reason: 'no request to any source');
      expect(network.asked, 0);
      final rows = await db
          .customSelect('SELECT COUNT(*) AS n FROM plugin_update_checks')
          .getSingle();
      expect(rows.data['n'], 0, reason: 'no check was recorded');
    });
  });
  group('the unpacked form and manifest sources (task 5.27)', () {
    test('every entry point starts with the constant guard', () {
      final repo = _repoRoot();
      expect(repo, isNotNull, reason: 'repository root not found');
      final install =
          '${repo!.path}/packages/golpo_plugin_host/lib/src/install';
      String code(String name) =>
          File('$install/$name')
              .readAsLinesSync()
              .where((l) => !l.trimLeft().startsWith('///'))
              .join('\n');
      final guard = RegExp(r'if \(golpoStoreSafe\)');
      // unpacked adapter stage; validator; manifest link stage and file
      // fetch; manifest file stage; manifest release stage.
      for (final entry in {
        'unpacked_source.dart': 1,
        'unpacked_validation.dart': 1,
        'manifest_link.dart': 2,
        'manifest_file.dart': 1,
        'repo_resolver.dart': 2,
      }.entries) {
        expect(
          guard.allMatches(code(entry.key)).length,
          greaterThanOrEqualTo(entry.value),
          reason: entry.key,
        );
      }
    });

    test('a store build refuses a manifest link, a manifest file and a '
        'manifest release with no request and nothing staged', () async {
      if (!golpoStoreSafe) {
        markTestSkipped('open build: manifest sources run');
        return;
      }
      final server = await FakeReleaseServer.start();
      addTearDown(server.close);
      final fetcher = server.fetcher();
      final release = RepositoryRelease(
        address: RepositoryAddress.tryParse(
          'https://github.com/acme/store-plugin',
        )!,
        tag: 'v1.0.0',
        assets: const [
          ReleaseAsset(
            name: 'manifest.json',
            url: 'https://cdn.example.org/r/manifest.json',
          ),
        ],
        unpacked: true,
      );
      final sources = <InstallSource>[
        ManifestLinkSource(
          'https://cdn.example.org/p/manifest.json',
          fetcher: fetcher,
        ),
        ManifestFileSource.bytes(manifest: [123, 125], bundle: [1]),
        release.source(release.assets.single, fetcher),
      ];
      final before = await InstallState.capture(root, db);
      for (final source in sources) {
        final outcome = await installer(storeSafe: false)
            .install(source, consent: _mustNotAsk);
        expect(outcome, isA<SourceNotAllowed>(), reason: source.origin);
      }
      // The entry points also refuse when reached directly.
      final base = Directory('${tmp.path}/direct')..createSync();
      final cancel = InstallCancellation();
      for (final source in sources.whereType<StagingInstallSource>()) {
        await expectLater(
          source.stage(base, cancel),
          throwsA(isA<PackageException>()),
          reason: source.origin,
        );
      }
      await expectLater(
        PackageLinkFileFetcher(fetcher)
            .fetch(Uri.parse('https://cdn.example.org/p/manifest.json')),
        completion(isA<FetchFailed>()),
      );
      expect(base.listSync(), isEmpty, reason: 'nothing is staged');
      expect(root.listSync(), isEmpty, reason: 'nothing is staged');
      expect(server.requests, isEmpty, reason: 'no manifest request is made');
      await expectNoResidue(root, db, before);
      expect(
        (await db
                .customSelect('SELECT COUNT(*) AS n FROM plugin_installs')
                .getSingle())
            .data['n'],
        0,
      );
    });

    test('a store build refuses an update of a plugin installed from a '
        'manifest link', () async {
      if (!golpoStoreSafe) {
        markTestSkipped('open build: update checks run');
        return;
      }
      final server = await FakeReleaseServer.start();
      addTearDown(server.close);
      final installer0 = installer(storeSafe: true);
      final outcome = await installer0.install(
        _KindSource(InstallSourceKind.bundled, firstPartyPackage),
        consent: _accept,
      );
      final id = (outcome as Installed).plugin.pluginId;
      await db.customStatement(
        "UPDATE plugin_installs SET source_kind = 'url', "
        "source_value = 'https://cdn.example.org/p/manifest.json' "
        'WHERE plugin_id = ?',
        [id],
      );
      final network = FakeNetwork();
      final checker = LinkUpdateChecker(
        updater: PluginUpdater(
          db: db,
          trustStore: TrustStore(db, firstParty: firstParty),
          root: root,
        ),
        db: db,
        fetcher: server.fetcher(),
        resolver: server.resolver(),
        network: network,
      );
      final check = await checker.check(id);
      expect(check, isA<CheckSkipped>());
      final apply = await checker.applyUpdate(id, consent: _mustNotAsk);
      expect(apply, isA<SourceNotAllowed>());
      expect(server.requests, isEmpty);
      expect(network.asked, 0);
      expect(
        root.listSync().whereType<Directory>().map((d) => d.path),
        isNot(contains(predicate<String>((p) => p.contains('install-')))),
      );
    });
  });
}
