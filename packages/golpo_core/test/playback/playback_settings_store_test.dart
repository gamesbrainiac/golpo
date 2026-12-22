import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../library/migration_test_support.dart';
import '../support/backup_test_support.dart';

Duration _s(int s) => Duration(seconds: s);

LibraryFeatureRegistry _registry([LibraryDatabase Function()? database]) =>
    LibraryFeatureRegistry()
      ..register(playbackLibraryFeature(database: database));

QueryExecutor _plain(File file) => NativeDatabase(file);

List<Map<String, Object?>> _rows(String path, String sql) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return [for (final r in db.select(sql)) Map.of(r)];
  } finally {
    db.close();
  }
}

Map<String, String> _table(String path, String table) => {
  for (final r in _rows(path, 'SELECT key, value FROM $table'))
    r['key']! as String: r['value']! as String,
};

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('golpo_playback_settings_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  LibraryDatabase open([LibraryFeatureRegistry? features]) =>
      openLibraryDatabase(
        path,
        features: features ?? _registry(),
        executor: _plain,
      );

  /// A v1 library at [path] holding [settings] in the core `settings` table.
  Future<void> seedOld(Map<String, String> settings) async {
    await createV1(path);
    // Raw SQL: drift would refuse a v1 file now that the schema is v2.
    final db = sqlite3.open(path);
    try {
      for (final MapEntry(:key, :value) in settings.entries) {
        db.execute('INSERT INTO settings (key, value) VALUES (?, ?)', [
          key,
          value,
        ]);
      }
    } finally {
      db.close();
    }
  }

  group('the store', () {
    test('reads the defaults of a new library', () async {
      final db = open();
      addTearDown(db.close);
      final store = DriftPlaybackSettingsStore(db);
      expect(await store.skipBack(), _s(15));
      expect(await store.skipForward(), _s(30));
      expect(await store.defaultSpeed(), PlaybackSpeed.normal);
      expect(await store.volumeBoost(), isFalse);
      expect(await store.smartRewind(), SmartRewindPolicy.standard());
      expect(await store.mixWithOthers(), isFalse);
      expect(await store.autoPlayNext(), isTrue);
      expect(await store.autoBookmarkOnPlay(), isTrue);
      expect(await store.autoBookmarkOnSkip(), isTrue);
      expect(await store.sleepFadeOut(), isTrue);
      expect(await store.shakeToExtend(), isTrue);
      expect(await store.sleepTimerNotifications(), isTrue);
      expect(await store.sleepAutoWindow(), const SleepTimerWindow());
      expect(await store.all(), isEmpty);
    });

    test('keeps every setting and overwrites on a second write', () async {
      final db = open();
      addTearDown(db.close);
      final store = DriftPlaybackSettingsStore(db);
      final custom = SmartRewindPolicy(
        steps: [SmartRewindStep(under: _s(30), rewind: _s(2))],
        beyond: _s(45),
      );
      await store.setSkipBack(_s(10));
      await store.setSkipBack(_s(20));
      await store.setSkipForward(_s(45));
      await store.setDefaultSpeed(PlaybackSpeed.of(1.35));
      await store.setDefaultSpeed(PlaybackSpeed.of(1.4));
      await store.setVolumeBoost(on: true);
      await store.setSmartRewind(custom);
      await store.setMixWithOthers(on: true);
      await store.setAutoPlayNext(on: false);
      await store.setAutoBookmarkOnPlay(on: false);
      await store.setAutoBookmarkOnSkip(on: false);
      await store.setSleepFadeOut(on: false);
      await store.setShakeToExtend(on: false);
      await store.setSleepTimerNotifications(on: false);
      const window = SleepTimerWindow(
        enabled: true,
        startMinute: 21 * 60,
        endMinute: 5 * 60,
        duration: Duration(minutes: 45),
      );
      await store.setSleepAutoWindow(window);
      expect(await store.notificationPermissionAsked(), isFalse);
      await store.setNotificationPermissionAsked();

      final again = DriftPlaybackSettingsStore(db);
      expect(await again.skipBack(), _s(20));
      expect(await again.skipForward(), _s(45));
      expect(await again.defaultSpeed(), PlaybackSpeed.of(1.4));
      expect(await again.volumeBoost(), isTrue);
      expect(await again.smartRewind(), custom);
      expect(await again.mixWithOthers(), isTrue);
      expect(await again.autoPlayNext(), isFalse);
      expect(await again.autoBookmarkOnPlay(), isFalse);
      expect(await again.autoBookmarkOnSkip(), isFalse);
      expect(await again.sleepFadeOut(), isFalse);
      expect(await again.shakeToExtend(), isFalse);
      expect(await again.sleepTimerNotifications(), isFalse);
      expect(await again.sleepAutoWindow(), window);
      expect(await again.notificationPermissionAsked(), isTrue);
      expect(await again.all(), {
        'autoBookmarkOnPlay': '0',
        'autoBookmarkOnSkip': '0',
        'autoPlayNext': '0',
        'defaultSpeedHundredths': '140',
        'mixWithOthers': '1',
        'notificationPermissionAsked': '1',
        'skipBackSeconds': '20',
        'shakeToExtend': '0',
        'sleepFadeOut': '0',
        'sleepTimerNotifications': '0',
        'skipForwardSeconds': '45',
        'sleepAutoWindow': '1,1260,300,45',
        'smartRewind': custom.encode(),
        'volumeBoost': '1',
      });
      await again.setVolumeBoost(on: false);
      expect(await store.volumeBoost(), isFalse);
      await again.setMixWithOthers(on: false);
      expect(await store.mixWithOthers(), isFalse);
      await again.setAutoPlayNext(on: true);
      expect(await store.autoPlayNext(), isTrue);
    });

    test(
      'rejects an interval that is not offered and writes nothing',
      () async {
        final db = open();
        addTearDown(db.close);
        final store = DriftPlaybackSettingsStore(db);
        expect(() => store.setSkipBack(_s(7)), throwsArgumentError);
        expect(() => store.setSkipForward(Duration.zero), throwsArgumentError);
        expect(await store.all(), isEmpty);
      },
    );

    test('unreadable stored values read as the defaults', () async {
      final db = open();
      addTearDown(db.close);
      for (final (key, value) in [
        ('skipBackSeconds', '7'),
        ('skipForwardSeconds', 'soon'),
        ('smartRewind', 'garbage'),
        ('defaultSpeedHundredths', 'fast'),
      ]) {
        await db.customInsert(
          'INSERT INTO playback_settings (key, value) VALUES (?, ?)',
          variables: [Variable.withString(key), Variable.withString(value)],
        );
      }
      final store = DriftPlaybackSettingsStore(db);
      expect(await store.skipBack(), _s(15));
      expect(await store.skipForward(), _s(30));
      expect(await store.smartRewind(), SmartRewindPolicy.standard());
      expect(await store.defaultSpeed(), PlaybackSpeed.normal);
    });
  });

  test('settings survive a restart of the file-backed library', () async {
    final custom = SmartRewindPolicy.standard().withEnabled(false);
    final first = open();
    final store = DriftPlaybackSettingsStore(first);
    await store.setSkipBack(_s(60));
    await store.setSkipForward(_s(90));
    await store.setDefaultSpeed(PlaybackSpeed.of(1.75));
    await store.setVolumeBoost(on: true);
    await store.setSmartRewind(custom);
    await first.close();

    final second = open();
    addTearDown(second.close);
    final reopened = DriftPlaybackSettingsStore(second);
    expect(await reopened.skipBack(), _s(60));
    expect(await reopened.skipForward(), _s(90));
    expect(await reopened.defaultSpeed(), PlaybackSpeed.of(1.75));
    expect(await reopened.volumeBoost(), isTrue);
    expect(await reopened.smartRewind(), custom);
  });

  test('an engine on the table keeps its intervals across a restart', () async {
    final first = open();
    final clock = FakeClock();
    final engine = PlaybackEngine(
      backend: FakeAudioBackend(clock),
      store: FakePlaybackStore(clock, {}),
      source: FakeBookSource(),
      clock: clock,
      settings: DriftPlaybackSettingsStore(first),
    );
    await engine.setSkipBackInterval(_s(20));
    await engine.setSkipForwardInterval(_s(45));
    await engine.dispose();
    await first.close();

    final second = open();
    addTearDown(second.close);
    expect(await DriftPlaybackSettingsStore(second).skipBack(), _s(20));
    expect(await DriftPlaybackSettingsStore(second).skipForward(), _s(45));
  });

  group('migration of the old settings keys', () {
    test('moves the three keys and deletes the old rows', () async {
      await seedOld({
        'playback.defaultSpeedHundredths': '125',
        'playback.volumeBoost': '1',
        'playback.smartRewind': SmartRewindPolicy.standard().encode(),
        'watch.folder': '/keep/me',
      });

      final db = open();
      addTearDown(db.close);
      final store = DriftPlaybackSettingsStore(db);
      expect(await store.defaultSpeed(), PlaybackSpeed.of(1.25));
      expect(await store.volumeBoost(), isTrue);
      expect(await store.smartRewind(), SmartRewindPolicy.standard());
      expect(await store.all(), hasLength(3));
      // Force the migration before reading the file directly.
      await db.customSelect('SELECT 1').get();
      expect(_table(path, 'settings'), {'watch.folder': '/keep/me'});
      expect(_table(path, 'playback_settings').keys, {
        'defaultSpeedHundredths',
        'volumeBoost',
        'smartRewind',
      });
    });

    test('moves only the keys that exist', () async {
      await seedOld({'playback.volumeBoost': '0'});
      final db = open();
      addTearDown(db.close);
      expect(await DriftPlaybackSettingsStore(db).all(), {'volumeBoost': '0'});
      expect(_table(path, 'settings'), isEmpty);
    });

    test('a library without the old keys gets an empty table', () async {
      await seedOld({'watch.folder': '/x'});
      final db = open();
      addTearDown(db.close);
      expect(await DriftPlaybackSettingsStore(db).all(), isEmpty);
      expect(_table(path, 'settings'), {'watch.folder': '/x'});
      expect(
        _rows(path, 'SELECT version FROM feature_schema').single['version'],
        2,
      );
    });

    test('runs once: a second open does not copy again', () async {
      await seedOld({'playback.volumeBoost': '1'});
      var db = open();
      await DriftPlaybackSettingsStore(db).setVolumeBoost(on: false);
      await db.close();
      db = open();
      addTearDown(db.close);
      expect(await DriftPlaybackSettingsStore(db).volumeBoost(), isFalse);
    });

    test('a failing step restores the library with the old keys', () async {
      await seedOld({
        'playback.defaultSpeedHundredths': '125',
        'playback.volumeBoost': '1',
      });
      final before = hashOf(path);

      for (final point in [
        MigrationPoint.versionApplied,
        MigrationPoint.versionCommitted,
        MigrationPoint.migrationVerified,
      ]) {
        final outcome = await testRunner(
          features: _registry(),
          hook: (p) {
            if (p == point) throw StateError('injected at $point');
          },
        ).prepare(path);
        expect(outcome, isA<LibraryMigrationFailed>(), reason: '$point');
        expect(hashOf(path), before, reason: '$point');
      }
      expect(_table(path, 'settings'), {
        'playback.defaultSpeedHundredths': '125',
        'playback.volumeBoost': '1',
      });
      expect(
        _rows(
          path,
          "SELECT 1 FROM sqlite_master WHERE name = 'playback_settings'",
        ),
        isEmpty,
      );

      // The next start without the failure migrates.
      final db = open();
      addTearDown(db.close);
      expect(await DriftPlaybackSettingsStore(db).volumeBoost(), isTrue);
    });
  });

  test('the table is registered under the feature id', () {
    final feature = playbackLibraryFeature();
    expect(feature.id, 'playback');
    expect(feature.tables, ['playback_settings', 'playback_bookmarks']);
    expect(feature.latestVersion, 2);
    expect(feature.backupSections, isEmpty);
  });

  test('the backup section appears in an export', () async {
    late final LibraryDatabase db;
    final features = _registry(() => db);
    db = open(features);
    addTearDown(db.close);
    await DriftPlaybackSettingsStore(db).setSkipForward(_s(45));
    await DriftPlaybackSettingsStore(db).setVolumeBoost(on: true);

    final fixed = fixedLibrary();
    final exporter = BackupExporter(
      library: fixed.library,
      progress: fixed.progress,
      settings: fixed.settings,
      storage: const StorageResolver(FixedStorageRoot(fixedRoot)),
      sourceFileSystem: fixed.source,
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
    expect((result as BackupExported).includedSections, contains('playback'));
    final entry = readZip(fs.bytesOf('/out/b.zip'))['sections/playback.json']!;
    expect(entry.json, {
      'settings': {'skipForwardSeconds': '45', 'volumeBoost': '1'},
    });
  });
}
