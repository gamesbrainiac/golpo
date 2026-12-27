// Tests for bundled first-party plugin seeding and restore (task 5.5 of
// add-plugin-runtime). Every key here is a TEST ONLY key.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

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

Future<LibraryDatabase> _openDb() async {
  final db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  return db;
}

/// A catalog over in-memory packages.
final class _Catalog implements BundledPluginCatalog {
  final entries = <BundledPluginPackage>[];
  Object? failure;
  var opens = 0;

  void add(String id, String version, List<int> bytes) {
    entries.removeWhere((e) => e.id == id);
    entries.add(
      BundledPluginPackage(
        id: id,
        version: version,
        open: () {
          opens++;
          return Stream.value(Uint8List.fromList(bytes));
        },
      ),
    );
  }

  @override
  Future<List<BundledPluginPackage>> packages() async {
    if (failure != null) throw failure!;
    return List.of(entries);
  }

  @override
  Future<Set<String>> reservedIds() async => {for (final e in entries) e.id};
}

const _firstId = 'org.librivox.catalog';
const _secondId = 'org.golpo.second';

late TestSigningKey _fp;
late TestSigningKey _pub;
late FirstPartyKeys _firstParty;
late FixtureSet _fixtures;

Future<Uint8List> _package(
  TestSigningKey? signer, {
  String id = _firstId,
  String version = '1.2.0',
}) async => buildZip(
  await signedPackageEntries(signer, overrides: {'id': id, 'version': version}),
);

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _fp = await TestSigningKey.fromLabel(firstPartyLabel);
    _pub = await TestSigningKey.fromLabel(pinnedLabel);
    _firstParty = FirstPartyKeys.of([_fp.key], productBuild: false);
    _fixtures = FixtureSet.read();
  });

  late Directory tmp;
  late Directory root;
  late LibraryDatabase db;
  late _Catalog catalog;
  late DateTime now;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-bundled-');
    root = Directory('${tmp.path}/root')..createSync();
    db = await _openDb();
    catalog = _Catalog();
    now = DateTime.utc(2026, 12, 10, 9);
  });

  tearDown(() async {
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  PluginInstaller installer({
    bool storeSafe = false,
    UpdateHandler? onUpdate,
    InstallStageObserver? onStage,
  }) => PluginInstaller(
    db: db,
    trustStore: TrustStore(db, firstParty: _firstParty, clock: () => now),
    root: root,
    storeSafe: storeSafe,
    clock: () => now,
    onUpdate: onUpdate,
    onStage: onStage,
  );

  BundledPluginSeeder seeder({
    PluginInstaller? using,
    ConsentHook? updateConsent,
    BundledPluginMode mode = BundledPluginMode.seed,
  }) => BundledPluginSeeder(
    installer: using ?? installer(),
    catalog: catalog,
    store: BundledSeedStore(db, clock: () => now),
    mode: mode,
    updateConsent: updateConsent ?? (_) async => ConsentDecision.decline,
  );

  Future<List<String>> installedIds() async => [
    for (final p in await InstalledPluginStore(db).all()) p.pluginId,
  ];

  Future<void> removeById(String id) async {
    // What removal (task 5.9) does to the install state: the row and files.
    await db.customStatement(
      'DELETE FROM plugin_installs WHERE plugin_id = ?',
      [id],
    );
    final dir = Directory('${root.path}/plugins/$id');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  Future<void> addFixtureCatalog() async {
    catalog
      ..add(
        _firstId,
        '1.2.0',
        File('${_fixtures.root.path}/good/first-party-search.golpo')
            .readAsBytesSync(),
      )
      ..add(
        _secondId,
        '1.0.0',
        await _package(_fp, id: _secondId, version: '1.0.0'),
      );
  }

  group('first launch', () {
    test('installs every bundled plugin as first-party, from a bundled '
        'source, without asking the user', () async {
      await addFixtureCatalog();
      final report = await seeder().seedOnFirstLaunch();

      expect(report.problems, isEmpty);
      expect(report.results.map((r) => r.status), [
        BundledSeedStatus.installed,
        BundledSeedStatus.installed,
      ]);
      final all = await InstalledPluginStore(db).all();
      expect(all.map((p) => p.pluginId), [_secondId, _firstId]);
      for (final p in all) {
        expect(p.trust, TrustLevel.firstParty);
        expect(p.sourceKind, InstallSourceKind.bundled);
        expect(p.enabled, isTrue);
        expect(
          await InstalledPluginStore(db).checkFiles(p, InstallLayout(root)),
          isA<InstalledFilesIntact>(),
        );
      }
      expect(await BundledSeedStore(db).all(), {_firstId, _secondId});
    });

    test('the second launch does nothing and reads no package', () async {
      await addFixtureCatalog();
      await seeder().seedOnFirstLaunch();
      final before = await InstallState.capture(root, db);
      final opened = catalog.opens;

      final report = await seeder().seedOnFirstLaunch();
      expect(report.results.map((r) => r.status), [
        BundledSeedStatus.current,
        BundledSeedStatus.current,
      ]);
      expect(catalog.opens, opened);
      await expectNoResidue(root, db, before);
    });

    test('a bundled plugin the user removed stays removed', () async {
      await addFixtureCatalog();
      await seeder().seedOnFirstLaunch();
      await removeById(_firstId);

      final report = await seeder().seedOnFirstLaunch();
      expect(report.of(_firstId)!.status, BundledSeedStatus.removedByUser);
      expect(report.of(_secondId)!.status, BundledSeedStatus.current);
      expect(await installedIds(), [_secondId]);
    });

    test('a bundled plugin added by an app update is installed once', () async {
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      await seeder().seedOnFirstLaunch();
      catalog.add(
        _secondId,
        '1.0.0',
        await _package(_fp, id: _secondId, version: '1.0.0'),
      );
      final report = await seeder().seedOnFirstLaunch();
      expect(report.of(_secondId)!.status, BundledSeedStatus.installed);
      expect(report.of(_firstId)!.status, BundledSeedStatus.current);
    });

    test('works in App Store-safe mode', () async {
      await addFixtureCatalog();
      final report = await seeder(using: installer(storeSafe: true))
          .seedOnFirstLaunch();
      expect(report.problems, isEmpty);
      expect(await installedIds(), [_secondId, _firstId]);
    });

    test('an empty catalog is fine; an unreadable one is reported', () async {
      expect((await seeder().seedOnFirstLaunch()).results, isEmpty);
      catalog.failure = StateError('no assets');
      final report = await seeder().seedOnFirstLaunch();
      expect(
        report.results.single.status,
        BundledSeedStatus.catalogUnavailable,
      );
      expect(report.catalogError, isA<StateError>());
    });
  });

  group('restore built-in plugins', () {
    test('brings a removed plugin back with the bundled version', () async {
      await addFixtureCatalog();
      await seeder().seedOnFirstLaunch();
      await removeById(_firstId);
      await seeder().seedOnFirstLaunch();
      expect(await installedIds(), [_secondId]);

      final report = await seeder().restoreBuiltIns();
      expect(report.of(_firstId)!.status, BundledSeedStatus.installed);
      expect(report.of(_secondId)!.status, BundledSeedStatus.current);
      final plugin = (await InstalledPluginStore(db).byId(_firstId))!;
      expect(plugin.version, '1.2.0');
      expect(plugin.sourceKind, InstallSourceKind.bundled);
      // The launch after a restore keeps it.
      await seeder().seedOnFirstLaunch();
      expect(await installedIds(), [_secondId, _firstId]);
    });

    test('restores a plugin that was never seeded, too', () async {
      await addFixtureCatalog();
      final report = await seeder().restoreBuiltIns();
      expect(report.problems, isEmpty);
      expect(await installedIds(), [_secondId, _firstId]);
    });

    test('never resets or downgrades an installed plugin', () async {
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      final inst = installer();
      // A newer first-party build installed by hand (file source).
      final outcome = await inst.install(
        PackageBytesSource(await _package(_fp, version: '2.0.0')),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>());
      // The first call only records that the plugin counts as seeded.
      await seeder(using: inst).restoreBuiltIns();
      final before = await InstallState.capture(root, db);

      final report = await seeder(using: inst).restoreBuiltIns();
      expect(report.of(_firstId)!.status, BundledSeedStatus.current);
      await expectNoResidue(root, db, before);
      expect((await InstalledPluginStore(db).byId(_firstId))!.version, '2.0.0');
    });
  });

  group('offer mode', () {
    BundledPluginSeeder offering({PluginInstaller? using}) =>
        seeder(mode: BundledPluginMode.offer, using: using);

    test('the default mode is seed', () {
      expect(
        BundledPluginSeeder(
          installer: installer(),
          catalog: catalog,
          store: BundledSeedStore(db),
        ).mode,
        BundledPluginMode.seed,
      );
    });

    test('a launch installs nothing and reads no package', () async {
      await addFixtureCatalog();
      final before = await InstallState.capture(root, db);
      for (var launch = 0; launch < 2; launch++) {
        final report = await offering().seedOnFirstLaunch();
        expect(report.problems, isEmpty);
        expect(report.results.map((r) => r.status), [
          BundledSeedStatus.offered,
          BundledSeedStatus.offered,
        ]);
      }
      expect(catalog.opens, 0);
      await expectNoResidue(root, db, before);
    });

    test('restoring installs nothing either', () async {
      await addFixtureCatalog();
      final report = await offering().restoreBuiltIns();
      expect(
        report.results.map((r) => r.status),
        everyElement(BundledSeedStatus.offered),
      );
      expect(await installedIds(), isEmpty);
    });

    test('plugins an earlier version seeded stay, and a removed one stays '
        'removed', () async {
      await addFixtureCatalog();
      await seeder().seedOnFirstLaunch();
      await removeById(_firstId);

      final report = await offering().seedOnFirstLaunch();
      expect(report.of(_firstId)!.status, BundledSeedStatus.offered);
      expect(report.of(_secondId)!.status, BundledSeedStatus.current);
      expect(await installedIds(), [_secondId]);
    });

    test(
      'an installed plugin is brought to the newer bundled version',
      () async {
        catalog.add(_firstId, '1.2.0', await _package(_fp));
        await seeder().seedOnFirstLaunch();
        catalog
          ..add(_firstId, '1.3.0', await _package(_fp, version: '1.3.0'))
          ..add(
            _secondId,
            '1.0.0',
            await _package(_fp, id: _secondId, version: '1.0.0'),
          );
        final updater = PluginUpdater(
          db: db,
          trustStore: TrustStore(db, firstParty: _firstParty, clock: () => now),
          root: root,
          storeSafe: false,
          clock: () => now,
        );
        final report = await offering(using: updater.installer)
            .seedOnFirstLaunch();
        expect(report.of(_firstId)!.outcome, isA<Updated>());
        expect(report.of(_secondId)!.status, BundledSeedStatus.offered);
        final all = await InstalledPluginStore(db).all();
        expect(all.map((p) => (p.pluginId, p.version)), [(_firstId, '1.3.0')]);
      },
    );
  });

  for (final mode in BundledPluginMode.values) {
    group('installOffered in ${mode.name} mode', () {
      late List<ConsentRequest> asked;

      setUp(() => asked = []);

      Future<BundledSeedResult> offered(
        String id, {
        ConsentDecision answer = ConsentDecision.accept,
      }) => seeder(mode: mode).installOffered(
        id,
        consent: (r) async {
          asked.add(r);
          expect(await installedIds(), isEmpty, reason: 'asked first');
          return answer;
        },
      );

      Future<void> expectRefusedUnasked(
        String id,
        BundledSeedStatus status,
      ) async {
        final before = await InstallState.capture(root, db);
        final result = await offered(id);
        expect(result.status, status);
        expect(result.isProblem, isTrue);
        expect(asked, isEmpty, reason: 'refused before the consent hook');
        await expectNoResidue(root, db, before);
      }

      test('asks, then installs only that plugin and marks it', () async {
        await addFixtureCatalog();
        final result = await offered(_firstId);
        expect(result.status, BundledSeedStatus.installed);
        final request = asked.single;
        expect(request.pluginId, _firstId);
        expect(request.trust, TrustLevel.firstParty);
        expect(request.requiresRiskAcknowledgement, isFalse);
        expect(request.sourceKind, InstallSourceKind.bundled);
        expect(await installedIds(), [_firstId]);
        expect(await BundledSeedStore(db).all(), {_firstId});
      });

      test('a declined consent installs nothing', () async {
        await addFixtureCatalog();
        final before = await InstallState.capture(root, db);
        final result = await offered(_firstId, answer: ConsentDecision.decline);
        expect(result.status, BundledSeedStatus.cancelled);
        expect(result.isProblem, isFalse);
        expect(asked, hasLength(1));
        await expectNoResidue(root, db, before);
      });

      test('a package signed by another key is refused unasked', () async {
        catalog.add(_firstId, '1.2.0', await _package(_pub));
        await expectRefusedUnasked(_firstId, BundledSeedStatus.notFirstParty);
      });

      test('an unsigned package is refused unasked', () async {
        catalog.add(_firstId, '1.2.0', await _package(null));
        await expectRefusedUnasked(_firstId, BundledSeedStatus.notFirstParty);
      });

      test('a package with another id is refused unasked', () async {
        catalog.add(_firstId, '1.2.0', await _package(_fp, id: _secondId));
        await expectRefusedUnasked(_firstId, BundledSeedStatus.mismatch);
      });

      test('a package with another version is refused unasked', () async {
        catalog.add(_firstId, '1.2.0', await _package(_fp, version: '1.1.0'));
        await expectRefusedUnasked(_firstId, BundledSeedStatus.mismatch);
      });

      test('a damaged package fails alone', () async {
        await addFixtureCatalog();
        catalog.add(_firstId, '1.2.0', const [1, 2, 3]);
        await expectRefusedUnasked(_firstId, BundledSeedStatus.failed);
        expect((await offered(_secondId)).status, BundledSeedStatus.installed);
      });

      test('an id that is not bundled is refused', () async {
        await addFixtureCatalog();
        await expectRefusedUnasked(
          'org.example.other',
          BundledSeedStatus.notBundled,
        );
      });

      test('an unreadable catalog is reported', () async {
        catalog.failure = StateError('no assets');
        await expectRefusedUnasked(
          _firstId,
          BundledSeedStatus.catalogUnavailable,
        );
      });

      test('an installed plugin is left alone', () async {
        await addFixtureCatalog();
        await offered(_firstId);
        final before = await InstallState.capture(root, db);
        asked.clear();
        expect((await offered(_firstId)).status, BundledSeedStatus.current);
        expect(asked, isEmpty);
        await expectNoResidue(root, db, before);
      });
    });
  }

  group('crash and failure', () {
    test(
      'a crash halfway through an install resumes on the next call',
      () async {
        await addFixtureCatalog();
        final crashing = installer(
          onStage: (stage) async {
            if (stage == InstallStage.filesMoved) {
              throw StateError('power loss');
            }
          },
        );
        final first = await seeder(using: crashing).seedOnFirstLaunch();
        expect(first.problems, hasLength(2));
        expect(await BundledSeedStore(db).all(), isEmpty);

        // Startup recovery, then the next launch.
        await installer().recover();
        final second = await seeder().seedOnFirstLaunch();
        expect(second.problems, isEmpty);
        expect(await installedIds(), [_secondId, _firstId]);
      },
    );

    test('a row committed before the marker was written is marked on the '
        'next call without installing again', () async {
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      await installer().install(
        BundledPluginSource(catalog.entries.single),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(await BundledSeedStore(db).isSeeded(_firstId), isFalse);
      final opened = catalog.opens;

      final report = await seeder().seedOnFirstLaunch();
      expect(report.results.single.status, BundledSeedStatus.current);
      expect(await BundledSeedStore(db).isSeeded(_firstId), isTrue);
      expect(catalog.opens, opened);
    });

    test('one bad package does not block the others and is reported', () async {
      final good = await _package(_fp, id: _secondId, version: '1.0.0');
      catalog
        ..add(_firstId, '1.2.0', [1, 2, 3, 4])
        ..add(_secondId, '1.0.0', good);
      final before = await InstallState.capture(root, db);

      final report = await seeder().seedOnFirstLaunch();
      expect(report.of(_secondId)!.status, BundledSeedStatus.installed);
      final bad = report.of(_firstId)!;
      expect(bad.status, BundledSeedStatus.failed);
      expect(bad.outcome, isA<PackageInvalid>());
      expect(report.problems, hasLength(1));
      await expectNoTraceOf(root, db, _firstId);
      expect(await installedIds(), [_secondId]);
      expect(before.entries.keys, isNot(contains('plugins/$_secondId')));
    });

    test('a package that is not first-party signed is refused, never '
        'auto-consented', () async {
      catalog
        ..add(_firstId, '1.2.0', await _package(_pub))
        ..add(
          _secondId,
          '1.0.0',
          await _package(null, id: _secondId, version: '1.0.0'),
        );
      final report = await seeder().seedOnFirstLaunch();
      expect(report.of(_firstId)!.status, BundledSeedStatus.notFirstParty);
      expect(report.of(_secondId)!.status, BundledSeedStatus.notFirstParty);
      await expectNoTraceOf(root, db, _firstId);
      await expectNoTraceOf(root, db, _secondId);
      expect(await installedIds(), isEmpty);
      expect(await BundledSeedStore(db).all(), isEmpty);
    });

    test('a package whose manifest differs from its catalog entry is '
        'refused', () async {
      catalog
        ..add(_firstId, '1.2.0', await _package(_fp, id: _secondId))
        ..add(
          'org.golpo.third',
          '1.0.0',
          await _package(_fp, version: '1.1.0'),
        );
      final report = await seeder().seedOnFirstLaunch();
      expect(report.of(_firstId)!.status, BundledSeedStatus.mismatch);
      expect(report.of('org.golpo.third')!.status, BundledSeedStatus.mismatch);
      expect(await installedIds(), isEmpty);
    });

    test('an unusable catalog version is reported', () async {
      catalog.add(_firstId, 'one', await _package(_fp));
      final report = await seeder().seedOnFirstLaunch();
      expect(report.results.single.status, BundledSeedStatus.invalidEntry);
    });
  });

  group('newer and older bundled versions', () {
    Future<void> seedOld() async {
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      await seeder().seedOnFirstLaunch();
    }

    test('a newer bundled version reaches the update handler, with the '
        'seeder\'s update consent, and is not auto-consented', () async {
      await seedOld();
      UpdateCandidate? got;
      final handler = installer(
        onUpdate: (c) async {
          got = c;
          final asked = await c.consent(
            ConsentRequest.of(
              manifest: c.package.manifest,
              trust: c.trust,
              signer: c.package.trust.publisherKey,
              source: c.source,
            ),
          );
          expect(asked, ConsentDecision.decline);
          return const InstallCancelled(
            InstallCancelReason.declined,
            InstallStage.consent,
          );
        },
      );
      catalog.add(_firstId, '1.3.0', await _package(_fp, version: '1.3.0'));

      final report = await seeder(using: handler).seedOnFirstLaunch();
      final result = report.results.single;
      expect(result.status, BundledSeedStatus.updateHandled);
      expect(result.outcome, isA<InstallCancelled>());
      expect(got!.installed.version, '1.2.0');
      expect(got!.package.manifest.version.toString(), '1.3.0');
      expect(got!.source.kind, InstallSourceKind.bundled);
      expect(got!.trust, TrustLevel.firstParty);
      expect((await InstalledPluginStore(db).byId(_firstId))!.version, '1.2.0');
    });

    test('without an update handler a newer bundled version changes '
        'nothing', () async {
      await seedOld();
      catalog.add(_firstId, '1.3.0', await _package(_fp, version: '1.3.0'));
      final before = await InstallState.capture(root, db);
      final report = await seeder().seedOnFirstLaunch();
      expect(report.results.single.status, BundledSeedStatus.updateAvailable);
      await expectNoResidue(root, db, before);
    });

    test('updateBundled asks the given consent, and only for a newer version '
        'of an installed plugin', () async {
      Future<ConsentDecision> never(ConsentRequest _) async =>
          fail('nothing to ask');
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      final asking = seeder(
        using: installer(
          onUpdate: (c) async {
            await c.consent(
              ConsentRequest.of(
                manifest: c.package.manifest,
                trust: c.trust,
                signer: c.package.trust.publisherKey,
                source: c.source,
              ),
            );
            return const InstallCancelled(
              InstallCancelReason.declined,
              InstallStage.consent,
            );
          },
        ),
      );
      // Not installed: an update never installs.
      expect(await asking.updateBundled(_firstId, consent: never), isNull);
      expect(await installedIds(), isEmpty);
      await asking.seedOnFirstLaunch();
      // Installed at the bundled version, and a plugin that is not bundled.
      expect(await asking.updateBundled(_firstId, consent: never), isNull);
      expect(await asking.updateBundled('org.other', consent: never), isNull);

      catalog.add(_firstId, '1.3.0', await _package(_fp, version: '1.3.0'));
      final asked = <String>[];
      final result = await asking.updateBundled(
        _firstId,
        consent: (r) async {
          asked.add(r.version);
          return ConsentDecision.decline;
        },
      );
      expect(asked, ['1.3.0']);
      expect(result!.status, BundledSeedStatus.updateHandled);
      expect(result.outcome, isA<InstallCancelled>());
      expect((await InstalledPluginStore(db).byId(_firstId))!.version, '1.2.0');

      catalog.add(_firstId, '1.1.0', await _package(_fp, version: '1.1.0'));
      expect(await asking.updateBundled(_firstId, consent: never), isNull);
    });

    test('the same or an older bundled version is a no-op and never '
        'reaches the handler', () async {
      await seedOld();
      var calls = 0;
      final handler = installer(
        onUpdate: (c) async {
          calls++;
          return const InstallCancelled(
            InstallCancelReason.cancelled,
            InstallStage.consent,
          );
        },
      );
      for (final v in ['1.2.0', '1.1.0', '0.9.0']) {
        catalog.add(_firstId, v, await _package(_fp, version: v));
        final report = await seeder(using: handler).seedOnFirstLaunch();
        expect(
          report.results.single.status,
          BundledSeedStatus.current,
          reason: v,
        );
      }
      expect(calls, 0);
      expect((await InstalledPluginStore(db).byId(_firstId))!.version, '1.2.0');
    });

    test('a newer sideloaded version is never downgraded by an older '
        'bundled one', () async {
      catalog.add(_firstId, '1.2.0', await _package(_fp));
      await installer().install(
        PackageBytesSource(await _package(_fp, version: '3.0.0')),
        consent: (_) async => ConsentDecision.accept,
      );
      final report = await seeder().seedOnFirstLaunch();
      expect(report.results.single.status, BundledSeedStatus.current);
      expect((await InstalledPluginStore(db).byId(_firstId))!.version, '3.0.0');
    });
  });

  group('the index file', () {
    List<int> index(Object? plugins, {int version = 1}) => utf8.encode(
      jsonEncode({
        'format': bundledIndexFormat,
        'version': version,
        'plugins': plugins,
      }),
    );

    Map<String, Object?> entry({
      Object? id = 'a.b',
      Object? version = '1.0.0',
      Object? name = 'A',
      Object? description = 'Finds books.',
      Object? file = 'a.golpo',
    }) => {
      'id': id,
      'version': version,
      'name': name,
      'description': description,
      'file': file,
    };

    test('parses entries', () {
      final longName = 'n' * maxBundledNameChars;
      final longText = 'd' * maxBundledDescriptionChars;
      final parsed = BundledPluginIndex.parse(
        index([
          entry(),
          {
            ...entry(id: 'c.d', name: longName, description: longText),
            'placeholder': true,
          },
        ]),
      );
      expect(parsed.entries.map((e) => e.id), ['a.b', 'c.d']);
      expect(parsed.entries.map((e) => e.name), ['A', longName]);
      expect(parsed.entries.map((e) => e.description), [
        'Finds books.',
        longText,
      ]);
      expect(parsed.entries.map((e) => e.placeholder), [false, true]);
    });

    test('rejects a wrong shape, duplicates, bad versions and paths', () {
      for (final bad in <List<int>>[
        utf8.encode('nope'),
        index('x'),
        index([], version: 2),
        index([entry(version: '1.0')]),
        index([entry(file: '../a.golpo')]),
        index([entry(file: '/a.golpo')]),
        index([entry(), entry(file: 'b.golpo')]),
        index([
          for (var i = 0; i <= maxBundledPlugins; i++)
            entry(id: 'p$i', file: 'p$i.golpo'),
        ]),
      ]) {
        expect(() => BundledPluginIndex.parse(bad), throwsFormatException);
      }
    });

    test('rejects a missing, blank or overlong name or description', () {
      final cases = <String, Map<String, Object?>>{
        'no name': entry()..remove('name'),
        'blank name': entry(name: ' '),
        'name is not text': entry(name: 7),
        'long name': entry(name: 'n' * (maxBundledNameChars + 1)),
        'no description': entry()..remove('description'),
        'blank description': entry(description: ''),
        'long description': entry(
          description: 'd' * (maxBundledDescriptionChars + 1),
        ),
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        expect(
          () => BundledPluginIndex.parse(index([value])),
          throwsFormatException,
          reason: key,
        );
      }
    });
  });

  group('migration', () {
    test('version 6 with data becomes version $pluginBundledSeededVersion '
        'and keeps the data', () async {
      final fresh = LibraryDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      final steps = pluginLibraryFeature().steps;
      final index = steps.indexWhere(
        (s) => s.name == pluginBundledSeededStepName,
      );
      expect(pluginBundledSeededVersion, 7);
      expect(steps[index].toVersion, pluginBundledSeededVersion);
      expect(steps[index - 1].name, pluginRevocationStepName);
      expect(steps[index - 1].toVersion, 6);
      expect(steps[index + 1].toVersion, 8);
      for (final step in steps.take(index)) {
        await step.apply(_Ctx(fresh));
      }
      await fresh.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        'from_host, size_bytes) VALUES (?, ?, ?, ?, ?, ?)',
        ['p', 1, 'info', 'hello', 0, 70],
      );
      await steps[index].apply(_Ctx(fresh));
      expect(
        await fresh.customSelect('SELECT * FROM plugin_logs').get(),
        hasLength(1),
      );
      await BundledSeedStore(fresh).markSeeded('p');
      await BundledSeedStore(fresh).markSeeded('p');
      expect(await BundledSeedStore(fresh).all(), {'p'});
    });
  });
}
