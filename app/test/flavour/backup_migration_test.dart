// A library backup moves from the store flavour to the open flavour
// (add-open-distribution task 1.10; build-flavours spec "Library backup is
// the migration path": move from store to open, secrets are not exported,
// backup from a newer version).
//
// WHAT THIS SHOWS, AND ITS LIMIT. The flavour is a compile-time constant
// (`app/lib/flavour/flavour.dart`), so one test process is one flavour; the
// two "runs" here are two separate devices (own database file, own
// keychain, own storage folder), as the two apps are two sandboxes
// (`me.nafiulis.golpo` and `me.nafiulis.golpo.open`). Backup code lives in
// `golpo_core` and has no flavour input at all: the manifest holds only
// `appVersion`, `schemaVersion`, section ids and versions, and nothing
// differs between a store and an open export. So the test proves the file is
// self-contained: whatever process exports it, any other device restores it.
// It does not compile the app twice; the cross-flavour runner (OPN-109)
// and a committed fixture would be needed for that, and the design allows
// neither (D10 only asks for this test). The test is meant to pass under
// both `--dart-define=GOLPO_FLAVOUR=store --dart-define=GOLPO_STORE_SAFE=true`
// and the default (open) defines.
//
// Real throughout: database files, the real exporter with the zlib
// deflater, the real importer and the app's backup sections, the plugin
// host's secret store. The newer-version file is a real export whose
// manifest is rewritten by this test (the only hand-made step; the main
// case has no hand-built archive).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

/// Values only the keychain may hold: a sign-in token and a content key.
const _token = 'tok-9f3a7c21-signin-TEST';
const _contentKey = 'ckey-5b81d0e4-content-TEST';

final _scan = SecretScan(const [leakKeyA, leakKeyB, _token, _contentKey]);

late SecretLeakLab _store;
late SecretLeakLab _open;

Future<BackupImportResult> _import(SecretLeakLab lab, File file) {
  final registry = BackupSectionRegistry();
  lab.features.registerBackupSections(registry);
  final root = Directory('${lab.dir.path}/storage')..createSync();
  final importer = BackupImporter(
    database: lab.db,
    storage: StorageResolver(FixedStorageRoot(root.path)),
    fileSystem: const IoImportFileSystem(),
    registry: registry,
    features: lab.features,
    progress: DriftProgressStore(lab.db),
    inflater: createIoZipInflater,
  );
  return importer.import(
    const IoImportFileSystem(),
    file.path,
    mode: BackupImportMode.merge,
  );
}

/// The same file with the manifest's format version raised.
Future<File> _newerVersionOf(File backup, String to) async {
  final entries = readZipEntries(await backup.readAsBytes());
  final out = File(to);
  const fs = IoImportFileSystem();
  final sink = await fs.createWrite(out.path);
  final zip = ZipStreamWriter(
    sink,
    modified: DateTime.utc(2026, 12, 25),
    deflater: createIoZipDeflater,
  );
  for (final e in entries.entries) {
    var bytes = e.value;
    if (e.key == 'manifest.json') {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      m['formatVersion'] = backupFormatVersion + 1;
      bytes = Uint8List.fromList(utf8.encode(jsonEncode(m)));
    }
    await zip.addBytes(e.key, bytes);
  }
  await zip.finish();
  await sink.flush();
  await sink.close();
  return out;
}

Future<String> _storeBookId() async => (await DriftLibraryRepository(
  _store.db,
  features: _store.features,
).listChildren(null)).single.id;

/// Everything the library holds, in one comparable value.
Future<Object> _dump(SecretLeakLab lab) async {
  final repo = DriftLibraryRepository(lab.db, features: lab.features);
  final books = await repo.listChildren(null);
  return {
    'books': [for (final b in books) b.id],
    'settings': await DriftSettingsStore(lab.db).readAll(),
    'bookmarks': [
      for (final b in books)
        for (final k in await DriftBookmarkStore(lab.db).list(b.id)) k.id,
    ],
  };
}

/// The app's plugin host on the device [lab].
PluginHost _pluginHost(SecretLeakLab lab, BundledPluginMode mode) =>
    buildAppPluginHost(
      database: lab.db,
      root: Directory('${lab.dir.path}/plugins'),
      presenter: NoSignInPresenter(),
      appVersion: '9.9.9',
      secureStore: lab.keychain,
      productBuild: false,
      bundledPlugins: mode,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    _store = await SecretLeakLab.create();
    _open = await SecretLeakLab.create();
    await _store.setKeys();
    await _store.keychain.write('golpo.plugin.$leakPluginId.token', _token);
    await _store.keychain.write(
      'golpo.plugin.$leakPluginId.contentKey',
      _contentKey,
    );
    await _store.addLibraryContent();
    final id = await _storeBookId();
    final progress = DriftProgressStore(_store.db);
    await progress.setPosition(id, 42000);
    await progress.flush();
    await DriftBookmarkStore(_store.db).insert(
      bookId: id,
      positionMs: 12000,
      createdAt: DateTime.utc(2026, 12, 24),
      kind: BookmarkKind.manual,
      note: 'the beacon',
    );
    // Download notification switches are included in backups; download
    // network settings are not (they are set by addLibraryContent).
    await DriftSettingsStore(_store.db)
        .setString('downloads.notify.progress', 'false');
  });
  tearDown(() async {
    await _store.dispose();
    await _open.dispose();
  });

  test('this run is one flavour; the backup carries none', () async {
    expect(golpoFlavour, isIn(Flavour.values));
    final backup = await _store.exportBackup();
    final manifest = jsonDecode(
      utf8.decode(readZipEntries(await backup.readAsBytes())['manifest.json']!),
    ) as Map<String, Object?>;
    expect(
      manifest.keys.toSet().intersection({
        'flavour',
        'flavor',
        'storeSafe',
        'applicationId',
        'releasesRepo',
      }),
      isEmpty,
      reason: '${manifest.keys}',
    );
    final text = utf8.decode(
      readZipEntries(await backup.readAsBytes())['manifest.json']!,
    );
    expect(text, isNot(contains('me.nafiulis')));
  });

  test('Move from store to open: library, progress, bookmarks and included '
      'settings arrive', () async {
    final backup = await _store.exportBackup();
    final result = await _import(_open, backup);
    expect(result, isA<BackupImported>(), reason: '$result');

    final repo = DriftLibraryRepository(_open.db, features: _open.features);
    final books = await repo.listChildren(null);
    expect(books.map((b) => b.id), [await _storeBookId()]);
    expect(books.single.title, 'Beacon Second Reader');

    final id = books.single.id;
    final progress = await DriftProgressStore(_open.db).getProgress(id);
    expect(progress?.positionMs, 42000);
    final bookmarks = await DriftBookmarkStore(_open.db).list(id);
    expect(bookmarks.map((b) => (b.positionMs, b.note)), [
      (12000, 'the beacon'),
    ]);

    final settings = await DriftSettingsStore(_open.db).readAll();
    expect(settings['theme.mode'], 'dark');
    expect(settings['library.sort'], 'title');
    expect(settings['downloads.notify.progress'], 'false');
    // Device-specific download network settings stay behind.
    expect(
      settings.keys.where((k) => k.startsWith('downloads.network.')),
      isEmpty,
    );
  });

  test('Secrets are not exported: no key, token or content key in any form, '
      'and the open run has none to use', () async {
    // The keychain really holds them (the control for the scan below).
    expect(
      _store.keychain.items.values,
      containsAll([leakKeyA, leakKeyB, _token, _contentKey]),
    );
    expect(
      _scan.findInText('x=${base64.encode(utf8.encode(_token))}'),
      isNotEmpty,
      reason: 'the scan must be able to fail',
    );

    final backup = await _store.exportBackup();
    expect(await _scan.findInFiles(backup.parent), isEmpty);

    final result = await _import(_open, backup);
    expect(result, isA<BackupImported>(), reason: '$result');
    // Nothing of the keychain came across: the plugin must sign in again.
    expect(_open.keychain.items, isEmpty);
    expect(await _open.secrets.read(leakPluginId, 'torboxApiKey'), isNull);
    expect(await _scan.findInFiles(_open.dir), isEmpty);
  });

  test(
    'A restore installs no plugin: not the import, and not the next start of '
    'an app that offers its plugins',
    () async {
      // The backup comes from an installation with the bundled plugins.
      final before = _pluginHost(_store, BundledPluginMode.seed);
      expect(await before.start(), isA<PluginHostReady>());
      await before.dispose();
      expect(
        await InstalledPluginStore(_store.db).all(),
        hasLength(bundledPluginIds.length),
      );

      final result = await _import(_open, await _store.exportBackup());
      expect(result, isA<BackupImported>(), reason: '$result');
      expect(await InstalledPluginStore(_open.db).all(), isEmpty);

      final after = _pluginHost(_open, BundledPluginMode.offer);
      final handle = await after.start();
      expect(handle, isA<PluginHostReady>());
      for (final id in bundledPluginIds) {
        expect(
          (handle as PluginHostReady).seeding!.of(id)!.status,
          BundledSeedStatus.offered,
        );
      }
      expect(await InstalledPluginStore(_open.db).all(), isEmpty);
      await after.dispose();
    },
  );

  test('Backup from a newer version is refused with the update message and '
      'changes nothing', () async {
    await _open.addLibraryContent();
    final before = await _dump(_open);
    final backup = await _store.exportBackup();
    final newer = await _newerVersionOf(
      backup,
      '${_open.dir.path}/newer-backup.zip',
    );

    final result = await _import(_open, newer);
    expect(result, isA<BackupImportRefused>(), reason: '$result');
    final refused = result as BackupImportRefused;
    expect(refused.kind, BackupRefusalKind.newerVersion);
    expect(refused.refusal.foundFormatVersion, backupFormatVersion + 1);
    expect(refused.message, backupNewerVersionMessage);
    expect(refused.message, contains('Update Golpo'));
    expect(await _dump(_open), before);
  });
}
