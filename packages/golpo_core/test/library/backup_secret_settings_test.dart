// A secret setting never reaches a library backup (add-librivox-debrid task
// 3.4; plugin-host-api spec "Secret not in a backup"; plugin-management spec
// "Secret setting rows").
//
// A listener's API key lives only in the platform keychain
// (`golpo.plugin.<id>.setting.<key>`, the host's `SecretSettingsStore`); the
// settings table, `plugin_settings` and every backup section never see it.
// `golpo_core` cannot import the host, so the keychain here is a plain map
// next to the database, holding the keys as the host store would; the host
// package proves the same with the real store, a real plugin and the app's
// sections (`golpo_plugin_host/test/security/secret_export_paths_test.dart`).
//
// What this file runs for real: a database FILE, the real library, progress
// and settings stores, and the real `BackupExporter` with the real zlib
// deflater writing a real file. The scan then looks for each key, as it is,
// percent-encoded, in base64 (three alignments) and in hex, in every byte of
// every file of the device and inside every compressed backup entry.
//
// A scan that cannot fail proves nothing: the controls scan a backup made
// from a setting the exclusion does not catch, and the same flow with the
// exporter's exclusion left out of the picture.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart' show readZip;
import '../support/secret_scan.dart';

/// A TorBox key placeholder, never a real key.
const _keyA = 'TEST-KEY';

/// A second key with characters that a URL and base64 write differently.
const _keyB = 'TEST KEY/b+c=9&x?y';

const _plugin = 'org.example.debrid';

/// The keychain names the host store uses for the two keys.
const _nameA = 'golpo.plugin.$_plugin.setting.torboxApiKey';
const _nameB = 'golpo.plugin.$_plugin.setting.premiumizeApiKey';

late Directory _dir;
late LibraryDatabase _db;

/// The platform keychain: where the keys are, and the only place.
final _keychain = <String, String>{};

/// What the app keeps in the settings table besides the plugin's own state.
Future<void> _ordinarySettings(DriftSettingsStore settings) async {
  await settings.setString('theme.mode', 'dark');
  await settings.setString('library.sort', 'title');
  await settings.setString('downloads.concurrent', '2');
  await settings.setString('downloads.wifiOnly', 'true');
  await settings.setString('downloads.network.$_plugin', 'wifi');
  await settings.setString('search.history', 'on');
}

Future<File> _export() async {
  final storage = Directory('${_dir.path}/storage')..createSync();
  final out = Directory('${_dir.path}/backups')..createSync();
  const fs = IoImportFileSystem();
  final repo = DriftLibraryRepository(_db);
  if ((await repo.listChildren(null)).isEmpty) {
    await repo.createBook(
      const NewBook(
        title: 'Beacon Second Reader',
        author: 'A. Reader',
        files: [NewBookFile(relativePath: 'part1.mp3', durationMs: 60000)],
      ),
    );
  }
  final exporter = BackupExporter(
    library: repo,
    progress: DriftProgressStore(_db),
    settings: DriftSettingsStore(_db),
    storage: StorageResolver(FixedStorageRoot(storage.path)),
    sourceFileSystem: fs,
    now: () => DateTime.utc(2026, 12, 24, 12),
    appVersion: '1.0.0+1',
    schemaVersion: LibraryDatabase.currentSchemaVersion,
    deflater: createIoZipDeflater,
  );
  final path = '${out.path}/golpo-backup-${out.listSync().length}.zip';
  final result = await exporter.export(
    BackupDestination(
      fileSystem: fs,
      path: path,
      freeSpaceBytes: () async => null,
    ),
  );
  expect(result, isA<BackupExported>(), reason: '$result');
  return File(path);
}

void main() {
  setUp(() {
    _dir = Directory.systemTemp.createTempSync('golpo-backup-secret-');
    _db = LibraryDatabase(NativeDatabase(File('${_dir.path}/golpo.db')));
    _keychain
      ..clear()
      ..[_nameA] = _keyA
      ..[_nameB] = _keyB;
  });
  tearDown(() async {
    await _db.close();
    _dir.deleteSync(recursive: true);
  });

  const secrets = [_keyA, _keyB];

  group('a backup of a device that holds both keys', () {
    test('holds neither, in any entry, any form, and no file of the device '
        'holds them either', () async {
      await _ordinarySettings(DriftSettingsStore(_db));
      final zip = await _export();

      final entries = readZip(await zip.readAsBytes());
      expect(
        entries.keys,
        containsAll([
          'manifest.json',
          'sections/library.json',
          'sections/progress.json',
          'sections/settings.json',
        ]),
      );
      // The ordinary settings did travel: the proof is not of an empty file.
      final settings = entries['sections/settings.json']!.text;
      expect(settings, contains('theme.mode'));
      expect(settings, contains('library.sort'));

      expect(findSecrets(await zip.readAsBytes(), secrets), isEmpty);
      for (final e in entries.values) {
        expect(findSecrets(e.bytes, secrets), isEmpty, reason: e.name);
      }
      await _db.close();
      final hits = await findSecretsInFiles(_dir, secrets);
      expect(hits, isEmpty, reason: '$hits');
      // The control that the keys exist on the device at all.
      expect(_keychain.values, containsAll(secrets));
    });
  });

  group('the exclusion rule', () {
    test(
      'keeps every setting named like a key out, whatever its value',
      () async {
        final settings = DriftSettingsStore(_db);
        await _ordinarySettings(settings);
        // Names a feature might have used for a key the listener typed.
        for (final name in [
          'plugin.torboxApiKey',
          'plugin.$_plugin.premiumizeApiKey',
          'plugin.torbox_api_key',
          'debrid.api-key',
          'debrid.token',
          'debrid.secret',
          'debrid.password',
        ]) {
          await settings.setString(name, _keyA);
          expect(isBackupSettingExcluded(name, _keyA), isTrue, reason: name);
        }
        await settings.setString('debrid.other', _keyB);
        final zip = await _export();
        final entries = readZip(await zip.readAsBytes());
        final hits = [
          for (final e in entries.values) ...findSecrets(e.bytes, [_keyA]),
        ];
        expect(hits, isEmpty);
        // `debrid.other` is not named like a key: the control below.
        expect(
          findSecrets(entries['sections/settings.json']!.bytes, [_keyB]),
          isNotEmpty,
        );
      },
    );

    test('control: a key under a name the rule does not catch IS exported, '
        'and the scan finds it inside the compressed entry', () async {
      await DriftSettingsStore(_db).setString('plugin.debrid.route', _keyA);
      final zip = await _export();
      // Raw file bytes may hide it in deflate; the entry never does.
      final entries = readZip(await zip.readAsBytes());
      expect(
        findSecrets(entries['sections/settings.json']!.bytes, [_keyA]),
        contains('$_keyA/raw'),
      );
      final hits = await findSecretsInFiles(zip.parent, [_keyA]);
      expect(
        hits,
        contains(
          predicate<String>((h) => h.contains('sections/settings.json')),
        ),
        reason: '$hits',
      );
    });

    test(
      'control: the scan finds every form of a key in a database file',
      () async {
        // A store without any rule, writing each form of the key as text.
        final forms = secretForms(_keyB);
        final settings = DriftSettingsStore(_db);
        for (final e in forms.entries) {
          await settings.setString('x.${e.key}', 'v=${e.value}!');
        }
        await _db.close();
        final hits = await findSecretsInFiles(_dir, [_keyB]);
        expect(hits, isNotEmpty);
        // The scan sees the raw form and a base64 alignment at least.
        expect(hits.join('\n'), contains('$_keyB/raw'));
        expect(hits.join('\n'), contains('$_keyB/base64+1'));
      },
    );

    test('the keychain names are never a backup setting key', () {
      // Whatever a feature wrote under the host's keychain names would be
      // excluded too (they contain `apikey`).
      expect(isBackupSettingExcluded(_nameA, _keyA), isTrue);
      expect(isBackupSettingExcluded(_nameB, _keyB), isTrue);
    });
  });
}
