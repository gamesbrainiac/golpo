import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import 'migration_test_support.dart';
import 'sample_feature.dart';

LibraryFeatureRegistry _registry(Iterable<LibraryFeature> features) {
  final registry = LibraryFeatureRegistry();
  features.forEach(registry.register);
  return registry;
}

/// Rows of [sql] on the file at [path], read without changing it.
List<Map<String, Object?>> _rows(String path, String sql) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return [for (final r in db.select(sql)) Map.of(r)];
  } finally {
    db.close();
  }
}

Map<String, int> _featureVersions(String path) => {
  for (final r in _rows(path, 'SELECT feature_id, version FROM feature_schema'))
    r['feature_id']! as String: r['version']! as int,
};

bool _hasTable(String path, String name) => _rows(
  path,
  "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = '$name'",
).isNotEmpty;

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_registry_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpenOutcome> prepare(Iterable<LibraryFeature> features) =>
      testRunner(features: _registry(features)).prepare(path);

  Future<R> withDb<R>(Future<R> Function(LibraryDatabase db) body) async {
    final db = LibraryDatabase(NativeDatabase(File(path)));
    try {
      return await body(db);
    } finally {
      await db.close();
    }
  }

  Matcher failedIn(
    String feature,
    LibraryMigrationFailure reason, {
    String? step,
  }) => isA<LibraryMigrationFailed>()
      .having((o) => o.reason, 'reason', reason)
      .having((o) => o.failedFeature, 'failedFeature', feature)
      .having((o) => o.failedStep, 'failedStep', step)
      .having((o) => o.databaseIntact, 'databaseIntact', isTrue);

  group('registration', () {
    void rejects(
      LibraryFeatureRegistry registry,
      LibraryFeature feature,
      String message,
    ) {
      expect(
        () => registry.register(feature),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.invalidValue, 'feature', feature.id)
              .having((e) => '${e.message}', 'message', contains(message)),
        ),
      );
    }

    LibraryMigrationStep step(int v, [String? name]) => LibraryMigrationStep(
      toVersion: v,
      name: name ?? 'f_m$v',
      apply: (db) async {},
    );

    test('accepts the sample and two features together', () {
      final registry = _registry([sampleFeature(), otherFeature()]);
      expect(registry.features.map((f) => f.id), ['sample', 'other']);
      expect(sampleFeature().latestVersion, 2);
    });

    test('rejects a duplicate id', () {
      final registry = _registry([sampleFeature()]);
      rejects(registry, sampleFeature(), 'already registered');
    });

    test('rejects an invalid id', () {
      rejects(
        LibraryFeatureRegistry(),
        const LibraryFeature(id: 'Bad', steps: []),
        'valid',
      );
    });

    test('rejects steps that skip a version', () {
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(id: 'f', steps: [step(1), step(3)]),
        'skip version 2',
      );
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(id: 'f', steps: [step(2)]),
        'skip version 1',
      );
    });

    test('rejects a repeated step name', () {
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(id: 'f', steps: [step(1, 'x'), step(2, 'x')]),
        'used twice',
      );
    });

    test('rejects tables that are not prefixed with the feature id', () {
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(id: 'f', steps: [step(1)], tables: ['notes']),
        'must be named f_<name>',
      );
    });

    test('rejects a core table and the bookkeeping table', () {
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(id: 'book', steps: [step(1)], tables: ['book_parts']),
        'core table',
      );
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(
          id: 'feature',
          steps: [step(1)],
          tables: ['feature_schema'],
        ),
        'core table',
      );
    });

    test('rejects a table another feature owns', () {
      final registry = LibraryFeatureRegistry()
        ..register(
          LibraryFeature(id: 'a_b', steps: [step(1)], tables: ['a_b_t']),
        );
      rejects(
        registry,
        LibraryFeature(id: 'a', steps: [step(1)], tables: ['a_b_t']),
        'already belongs to a_b',
      );
    });

    test('rejects a book table that is not declared', () {
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(
          id: 'f',
          steps: [step(1)],
          tables: ['f_a'],
          bookTables: {'f_b': 'book_id'},
        ),
        'not in tables',
      );
    });

    test('rejects reserved and duplicate backup section ids', () {
      FunctionBackupSection section(String id) => FunctionBackupSection(
        id: id,
        version: 1,
        export: (_) async => const BackupSectionExport(null),
      );
      rejects(
        LibraryFeatureRegistry(),
        LibraryFeature(
          id: 'f',
          steps: [],
          backupSections: [section('progress')],
        ),
        'Reserved',
      );
      final registry = _registry([sampleFeature()]);
      rejects(
        registry,
        LibraryFeature(id: 'g', steps: [], backupSections: [section('sample')]),
        'another feature',
      );
      // Nothing was registered by the failed attempts.
      expect(registry.features.map((f) => f.id), ['sample']);
    });

    test('the reserved names are the real core tables', () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      try {
        expect({
          for (final t in db.allTables) t.actualTableName,
          featureSchemaTable,
        }, coreLibraryTableNames);
      } finally {
        await db.close();
      }
    });
  });

  group('migrating', () {
    test('creates the tables in a new database', () async {
      final outcome = await prepare([sampleFeature()]) as LibraryOpened;

      expect(outcome.created, isTrue);
      expect(outcome.migratedFeatures, ['sample']);
      expect(_featureVersions(path), {'sample': 2});
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);
      await withDb((db) async {
        final notes = SampleNotes(db);
        await db
            .into(db.items)
            .insert(
              ItemsCompanion.insert(
                id: 'b',
                kind: ItemKind.book,
                title: 'B',
                addedAt: DateTime.utc(2026),
              ),
            );
        await notes.add('b', 'hello');
        expect(await notes.notesOf('b'), ['hello']);
      });
    });

    test('runs for an existing library without touching its data', () async {
      await createV1(path);
      final before = _rows(path, 'SELECT * FROM progress ORDER BY book_id');

      final outcome = await prepare([sampleFeature()]) as LibraryOpened;

      expect(outcome.created, isFalse);
      expect(outcome.migrated, isTrue);
      expect((outcome.fromVersion, outcome.toVersion), (1, 1));
      expect(outcome.migratedFeatures, ['sample']);
      expect(userVersionOf(path), 1, reason: 'the core version is unchanged');
      expect(_featureVersions(path), {'sample': 2});
      expect(_rows(path, 'SELECT * FROM progress ORDER BY book_id'), before);
      expect(File(LibraryDbFiles.marker(path)).existsSync(), isFalse);
    });

    test('opening again with nothing pending changes nothing', () async {
      await createV1(path);
      await prepare([sampleFeature()]);
      final hash = hashOf(path);

      final outcome = await prepare([sampleFeature()]) as LibraryOpened;

      expect(outcome.migrated, isFalse);
      expect(outcome.migratedFeatures, isEmpty);
      expect(hashOf(path), hash);
    });

    test('a later feature version upgrades the stored data', () async {
      await createV1(path);
      await prepare([sampleFeature(maxVersion: 1)]);
      expect(_featureVersions(path), {'sample': 1});
      await withDb((db) async {
        final notes = SampleNotes(db);
        await notes.add('book-a', '!important');
        await notes.add('book-a', 'plain');
      });

      final outcome = await prepare([sampleFeature()]) as LibraryOpened;

      expect(outcome.migratedFeatures, ['sample']);
      expect(_featureVersions(path), {'sample': 2});
      await withDb((db) async {
        expect(await SampleNotes(db).pinnedTexts(), ['!important']);
        expect(await SampleNotes(db).notesOf('book-a'), [
          '!important',
          'plain',
        ]);
      });
    });

    test('two features register together and upgrade independently', () async {
      await createV1(path);
      final first = await prepare([sampleFeature(), otherFeature()]);
      expect((first as LibraryOpened).migratedFeatures, ['sample', 'other']);
      expect(_featureVersions(path), {'sample': 2, 'other': 1});

      final second = await prepare([
        sampleFeature(),
        otherFeature(maxVersion: 2),
      ]) as LibraryOpened;
      expect(second.migratedFeatures, ['other']);
      expect(_featureVersions(path), {'sample': 2, 'other': 2});
      expect(
        _rows(path, 'PRAGMA table_info(other_marks)').map((c) => c['name']),
        contains('label'),
      );
    });
  });

  group('failure', () {
    test('a failing first step restores the library byte for byte', () async {
      await createV1(path);
      final before = hashOf(path);
      final failing = LibraryFeature(
        id: 'sample',
        tables: const ['sample_notes'],
        steps: [
          LibraryMigrationStep(
            toVersion: 1,
            name: 'sample_m0001_boom',
            apply: (db) async {
              await db.execute('CREATE TABLE sample_notes (x INTEGER)');
              throw StateError('boom');
            },
          ),
        ],
      );

      final outcome = await prepare([failing]);

      expect(
        outcome,
        failedIn(
          'sample',
          LibraryMigrationFailure.stepFailed,
          step: 'sample_m0001_boom',
        ),
      );
      expect(hashOf(path), before);
      expect(outcome.toString(), isNot(contains(dir.path)));
      expect(File(LibraryDbFiles.marker(path)).existsSync(), isFalse);
    });

    test('a failing later version restores the earlier version', () async {
      await createV1(path);
      await prepare([sampleFeature(maxVersion: 1)]);
      await withDb((db) => SampleNotes(db).add('book-a', '!x'));
      final before = hashOf(path);

      final outcome = await prepare([sampleFeature(failV2: true)]);

      expect(
        outcome,
        failedIn('sample', LibraryMigrationFailure.stepFailed, step: sampleV2),
      );
      expect(hashOf(path), before);
      expect(_featureVersions(path), {'sample': 1});
    });

    test('the second feature failing restores the first one too', () async {
      await createV1(path);
      final before = hashOf(path);
      final bad = LibraryFeature(
        id: 'bad',
        steps: [
          LibraryMigrationStep(
            toVersion: 1,
            name: 'bad_m0001',
            apply: (db) => throw StateError('x'),
          ),
        ],
      );

      final outcome = await prepare([sampleFeature(), bad]);

      expect(
        outcome,
        failedIn('bad', LibraryMigrationFailure.stepFailed, step: 'bad_m0001'),
      );
      expect(hashOf(path), before);
      expect(_hasTable(path, 'sample_notes'), isFalse);
    });

    test('a failure at every feature point restores the library', () async {
      await createV1(path);
      final before = hashOf(path);
      for (final point in [
        MigrationPoint.versionStarted,
        MigrationPoint.versionApplied,
        MigrationPoint.versionCommitted,
        MigrationPoint.migrationVerified,
      ]) {
        final outcome = await testRunner(
          features: _registry([sampleFeature()]),
          hook: (p) {
            if (p == point) throw StateError('injected at $point');
          },
        ).prepare(path);
        expect(outcome, isA<LibraryMigrationFailed>(), reason: '$point');
        expect(
          (outcome as LibraryMigrationFailed).databaseIntact,
          isTrue,
          reason: '$point',
        );
        expect(hashOf(path), before, reason: '$point');
      }
    });

    test('a failure creating a new database leaves nothing behind', () async {
      final outcome = await prepare([sampleFeature(failV2: true)]);

      expect(
        outcome,
        failedIn('sample', LibraryMigrationFailure.stepFailed, step: sampleV2),
      );
      expect(filesIn(dir), isEmpty);
    });

    test('a book table without a cascading key fails verification', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await prepare([sampleFeature(noCascade: true)]);

      expect(
        outcome,
        failedIn('sample', LibraryMigrationFailure.verificationFailed),
      );
      expect(hashOf(path), before);
    });

    test('a table the feature did not declare fails verification', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await prepare([sampleFeature(strayTable: true)]);

      expect(
        outcome,
        failedIn('sample', LibraryMigrationFailure.verificationFailed),
      );
      expect(hashOf(path), before);
    });
  });

  group('deleting a book', () {
    late LibraryFeatureRegistry registry;

    Future<R> withRepo<R>(
      Future<R> Function(DriftLibraryRepository repo, LibraryDatabase db) body,
    ) => withDb(
      (db) => body(DriftLibraryRepository(db, features: registry), db),
    );

    Future<void> setUpLibrary(LibraryFeature feature) async {
      registry = _registry([feature]);
      await testRunner(features: registry).prepare(path);
    }

    test('removes the feature rows through the foreign key', () async {
      await setUpLibrary(sampleFeature(withHook: false));
      await withRepo((repo, db) async {
        final a = await repo.createBook(const NewBook(title: 'A'));
        final b = await repo.createBook(const NewBook(title: 'B'));
        final notes = SampleNotes(db);
        await notes.add(a.id, 'a1');
        await notes.add(b.id, 'b1');

        await repo.delete(a.id);

        expect(await notes.notesOf(a.id), isEmpty);
        expect(await notes.notesOf(b.id), ['b1']);
      });
    });

    test('runs the hook for data without a foreign key', () async {
      final log = <String>[];
      await setUpLibrary(sampleFeature(hookLog: log));
      await withRepo((repo, db) async {
        final a = await repo.createBook(const NewBook(title: 'A'));
        final b = await repo.createBook(const NewBook(title: 'B'));
        final notes = SampleNotes(db);
        await notes.tag(a.id, 'x');
        await notes.tag(b.id, 'y');

        await repo.delete(a.id);

        expect(log, [a.id]);
        expect(await notes.count('sample_tags'), 1);
      });
    });

    test('a hook that fails cancels the whole delete', () async {
      await setUpLibrary(
        sampleFeature(onDeleted: (db, id) => throw StateError('hook failed')),
      );
      await withRepo((repo, db) async {
        final a = await repo.createBook(const NewBook(title: 'A'));
        final notes = SampleNotes(db);
        await notes.add(a.id, 'a1');
        await notes.tag(a.id, 'x');

        await expectLater(repo.delete(a.id), throwsStateError);

        expect(await repo.getBook(a.id), isNotNull);
        expect(await notes.notesOf(a.id), ['a1']);
        expect(await notes.count('sample_tags'), 1);
      });
    });

    test('a failure after the hook ran rolls the hook back', () async {
      registry = _registry([sampleFeature()]);
      await testRunner(features: registry).prepare(path);
      await withDb((db) async {
        final repo = DriftLibraryRepository(
          db,
          features: registry,
          writeStepHook: (step) {
            if (step == 'item-deleted') throw StateError('crash');
          },
        );
        final a = await repo.createBook(const NewBook(title: 'A'));
        final notes = SampleNotes(db);
        await notes.tag(a.id, 'x');

        await expectLater(repo.delete(a.id), throwsStateError);

        expect(await notes.count('sample_tags'), 1);
        expect(await repo.getBook(a.id), isNotNull);
      });
    });

    test('deleting a folder reaches the books inside it', () async {
      final log = <String>[];
      await setUpLibrary(sampleFeature(hookLog: log));
      await withRepo((repo, db) async {
        final folder = await repo.createFolder(title: 'F');
        final inside = await repo.createBook(
          NewBook(title: 'In', parentId: folder.id),
        );
        final outside = await repo.createBook(const NewBook(title: 'Out'));
        final notes = SampleNotes(db);
        await notes.add(inside.id, 'n');
        await notes.tag(inside.id, 't');
        await notes.tag(outside.id, 'keep');

        await repo.delete(folder.id);

        expect(log, [inside.id]);
        expect(await notes.count('sample_notes'), 0);
        expect(await notes.count('sample_tags'), 1);
      });
    });
  });

  group('features this build does not register', () {
    test('their tables and rows survive and still cascade', () async {
      await createV1(path);
      await prepare([sampleFeature(), otherFeature()]);
      await withDb((db) => SampleNotes(db).add('book-a', 'kept'));

      final outcome = await prepare([otherFeature()]) as LibraryOpened;

      expect(outcome.migrated, isFalse);
      expect(outcome.newerFeatures, isEmpty);
      expect(_featureVersions(path), {'sample': 2, 'other': 1});
      await withDb((db) async {
        expect(await SampleNotes(db).notesOf('book-a'), ['kept']);
        // The foreign key still removes the rows of the unknown feature.
        await DriftLibraryRepository(db).delete('book-a');
        expect(await SampleNotes(db).notesOf('book-a'), isEmpty);
      });
    });

    test('a library with no registry opens a database that has them', () async {
      await createV1(path);
      await prepare([sampleFeature()]);
      final hash = hashOf(path);

      final outcome = await testRunner().prepare(path) as LibraryOpened;

      expect(outcome.migrated, isFalse);
      expect(hashOf(path), hash);
    });
  });

  group('a feature version newer than registered', () {
    test('is reported, untouched and disabled; the library opens', () async {
      await createV1(path);
      await prepare([sampleFeature(), otherFeature()]);
      await withDb((db) => SampleNotes(db).add('book-a', '!n'));
      final hash = hashOf(path);

      final registry = _registry([
        sampleFeature(maxVersion: 1),
        otherFeature(),
      ]);
      final outcome =
          await testRunner(features: registry).prepare(path) as LibraryOpened;

      expect(outcome.migrated, isFalse);
      expect(outcome.newerFeatures, hasLength(1));
      final newer = outcome.newerFeatures.single;
      expect(
        (newer.featureId, newer.foundVersion, newer.supportedVersion),
        ('sample', 2, 1),
      );
      expect(hashOf(path), hash, reason: 'nothing was written');
      expect(registry.isEnabled('sample'), isFalse);
      expect(registry.isEnabled('other'), isTrue);
      expect(registry.disabledFeatureIds, {'sample'});
    });

    test('its hook and backup section are not used', () async {
      await createV1(path);
      await prepare([sampleFeature()]);
      final log = <String>[];
      final registry = _registry([sampleFeature(maxVersion: 1, hookLog: log)]);
      await testRunner(features: registry).prepare(path);

      await withDb((db) async {
        await DriftLibraryRepository(db, features: registry).delete('book-a');
      });
      final target = BackupSectionRegistry();
      registry.registerBackupSections(target);

      expect(log, isEmpty);
      expect(target.sections, isEmpty);
    });

    test('does not stop another feature from migrating', () async {
      await createV1(path);
      await prepare([sampleFeature()]);

      final outcome = await prepare([
        sampleFeature(maxVersion: 1),
        otherFeature(),
      ]) as LibraryOpened;

      expect(outcome.migratedFeatures, ['other']);
      expect(outcome.newerFeatures.single.featureId, 'sample');
      expect(_featureVersions(path), {'sample': 2, 'other': 1});
    });
  });

  group('backup sections', () {
    test('the feature section appears in an export', () async {
      final feature = LibraryFeature(
        id: 'sample',
        steps: const [],
        backupSections: [
          FunctionBackupSection(
            id: 'sample',
            version: 1,
            export: (_) async => const BackupSectionExport({
              'notes': ['a'],
            }),
          ),
        ],
      );
      final features = _registry([feature]);
      final exporter = BackupExporter(
        library: fixedLibrary().library,
        progress: fixedLibrary().progress,
        settings: fixedLibrary().settings,
        storage: const StorageResolver(FixedStorageRoot(fixedRoot)),
        sourceFileSystem: fixedLibrary().source,
        now: () => fixedNow,
        appVersion: '1.0.0+1',
        schemaVersion: LibraryDatabase.currentSchemaVersion,
      );
      features.registerBackupSections(exporter.registry);
      final fs = CaptureFileSystem();

      final result = await exporter.export(
        BackupDestination(fileSystem: fs, path: '/out/b.zip'),
      );

      expect(result, isA<BackupExported>());
      expect((result as BackupExported).includedSections, contains('sample'));
      expect(
        readZip(fs.bytesOf('/out/b.zip')).keys,
        contains('sections/sample.json'),
      );
    });
  });

  test('openLibraryDatabase wires the registry end to end', () async {
    final features = _registry([sampleFeature()]);
    final db = openLibraryDatabase(path, features: features);
    try {
      await SampleNotes(db).count('sample_notes');
      expect(_featureVersions(path), {'sample': 2});
    } finally {
      await db.close();
    }
  });
}
