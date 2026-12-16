// A library database made before the plugin feature was registered (the
// tablet's v1 or v2 library) gets the plugin tables at the next open, and
// keeps its books (design W4 of add-plugin-runtime; task 8.5).

import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:path/path.dart' as p;

/// The checked-in shipped-v1 library (no feature tables at all).
final _v1Fixture = p.join(
  '..',
  'packages',
  'golpo_core',
  'test',
  'fixtures',
  'db',
  'library_v1.sqlite',
);

/// The registry the app registers now.
LibraryFeatureRegistry _appRegistry() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container.read(libraryFeatureRegistryProvider);
}

/// The database at [path] opened like the app does, with [features].
LibraryDatabase _open(String path, LibraryFeatureRegistry features) {
  final db = openLibraryDatabase(
    path,
    features: features,
    executor: NativeDatabase.new,
  );
  addTearDown(db.close);
  return db;
}

Future<Map<String, int>> _featureVersions(LibraryDatabase db) async {
  final rows = await db
      .customSelect('SELECT feature_id, version FROM $featureSchemaTable')
      .get();
  return {
    for (final r in rows) r.read<String>('feature_id'): r.read<int>('version'),
  };
}

Future<Set<String>> _tables(LibraryDatabase db) async {
  final rows = await db
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
      .get();
  return {for (final r in rows) r.read<String>('name')};
}

Future<List<String>> _bookTitles(LibraryDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT title FROM items WHERE kind = 'book' ORDER BY title",
      )
      .get();
  return [for (final r in rows) r.read<String>('title')];
}

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo-plugin-upgrade-');
    path = p.join(dir.path, 'golpo_library.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  test('the app registers the plugin feature next to playback', () {
    final ids = [for (final f in _appRegistry().features) f.id];
    expect(ids, containsAll(<String>[playbackFeatureId, pluginFeatureId]));
  });

  test(
    'a shipped v1 library gains the plugin tables and keeps its books',
    () async {
      File(_v1Fixture).copySync(path);
      final plugin = pluginLibraryFeature();

      final db = _open(path, _appRegistry());
      final titles = await _bookTitles(db);

      expect(titles, ['Débuts', 'Pather Panchali']);
      expect(await _tables(db), containsAll(plugin.tables));
      expect(
        (await _featureVersions(db))[pluginFeatureId],
        plugin.latestVersion,
      );
    },
  );

  test(
    'a current library made with playback only gains the plugin tables',
    () async {
      // The app as it shipped before this task: playback was the only
      // feature.
      final before = LibraryFeatureRegistry();
      late final LibraryDatabase old;
      before.register(playbackLibraryFeature(database: () => old));
      old = openLibraryDatabase(
        path,
        features: before,
        executor: NativeDatabase.new,
      );
      await DriftLibraryRepository(old, features: before).createBook(
        const NewBook(
          title: 'Aranyak',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: 1000)],
        ),
      );
      expect(await _tables(old), isNot(contains('plugin_installs')));
      await old.close();

      final db = _open(path, _appRegistry());
      final plugin = pluginLibraryFeature();
      expect(await _bookTitles(db), ['Aranyak']);
      expect(await _tables(db), containsAll(plugin.tables));
      final versions = await _featureVersions(db);
      expect(versions[pluginFeatureId], plugin.latestVersion);
      expect(versions[playbackFeatureId], isNotNull);

      // The new tables are usable at once by the host's stores.
      await db.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        'VALUES (?, ?, ?, ?)',
        ['org.example', 'k', 'v', 2],
      );
      final kv = await db
          .customSelect(
            'SELECT value FROM plugin_kv WHERE plugin_id = ?',
            variables: const [Variable<String>('org.example')],
          )
          .getSingle();
      expect(kv.read<String>('value'), 'v');
    },
  );
}
