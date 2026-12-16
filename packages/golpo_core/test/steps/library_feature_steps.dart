/// Steps for the feature-owned table scenarios (LIB-117): a sample feature
/// registered through [LibraryFeatureRegistry] on real database files.
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../library/migration_test_support.dart';
import '../library/sample_feature.dart';
import 'registry.dart';

/// The temp directory, registry and database of one scenario.
final class _FeatureWorld {
  _FeatureWorld()
    : dir = Directory.systemTemp.createTempSync('golpo_bdd_feat_');

  static _FeatureWorld of(ScenarioContext ctx) =>
      (ctx.state['featureWorld'] ??= _FeatureWorld()) as _FeatureWorld;

  final Directory dir;
  String get path => '${dir.path}/$dbName';

  int featureVersion = 1;
  LibraryOpenOutcome? outcome;
  LibraryDatabase? db;
  late String bookId;

  LibraryFeatureRegistry registry({bool failV2 = false}) =>
      LibraryFeatureRegistry()
        ..register(sampleFeature(maxVersion: featureVersion, failV2: failV2));

  Future<void> dispose() async {
    await db?.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// Registers the feature-owned table steps.
void registerLibraryFeatureSteps(StepRegistry registry) {
  registry.define('a feature registered a table at schema version {int}', (
    ctx,
    args,
  ) {
    _FeatureWorld.of(ctx).featureVersion = args.single as int;
  });

  registry.define('a version {int} database is opened', (ctx, args) async {
    final w = _FeatureWorld.of(ctx);
    expect(args.single, 1);
    await createV1(w.path);
    w.outcome = await testRunner(features: w.registry()).prepare(w.path);
  });

  registry.define(
    'the table is created by the same migration run and a failure restores the original database',
    (ctx, args) async {
      final w = _FeatureWorld.of(ctx);
      try {
        final opened = w.outcome! as LibraryOpened;
        expect(opened.migratedFeatures, ['sample']);
        expect(userVersionOf(w.path), LibraryDatabase.currentSchemaVersion);
        final db = LibraryDatabase(NativeDatabase(File(w.path)));
        try {
          expect(await SampleNotes(db).count('sample_notes'), 0);
        } finally {
          await db.close();
        }

        // The same run with a step that fails: the original comes back.
        final other = '${w.dir.path}/failing.sqlite';
        await createV1(other);
        final before = hashOf(other);
        final failed = await testRunner(features: w.registry(failV2: true))
            .prepare(other);
        expect(failed, isA<LibraryMigrationFailed>());
        expect((failed as LibraryMigrationFailed).databaseIntact, isTrue);
        expect(failed.failedFeature, 'sample');
        expect(hashOf(other), before);
      } finally {
        await w.dispose();
      }
    },
  );

  registry.define('a feature table holds rows for a book', (ctx, args) async {
    final w = _FeatureWorld.of(ctx);
    w.featureVersion = 2;
    final features = w.registry();
    await testRunner(features: features).prepare(w.path);
    final db = w.db = LibraryDatabase(NativeDatabase(File(w.path)));
    final book = await DriftLibraryRepository(
      db,
      features: features,
    ).createBook(const NewBook(title: 'Pather Panchali'));
    w.bookId = book.id;
    await SampleNotes(db).add(book.id, 'a note');
    await SampleNotes(db).tag(book.id, 'a tag');
  });

  registry.define('the book is deleted', (ctx, args) async {
    final w = _FeatureWorld.of(ctx);
    await DriftLibraryRepository(
      w.db!,
      features: w.registry(),
    ).delete(w.bookId);
  });

  registry.define('those rows no longer exist', (ctx, args) async {
    final w = _FeatureWorld.of(ctx);
    try {
      final notes = SampleNotes(w.db!);
      expect(await notes.notesOf(w.bookId), isEmpty);
      expect(await notes.count('sample_notes'), 0);
      expect(await notes.count('sample_tags'), 0);
    } finally {
      await w.dispose();
    }
  });
}
