/// Step definitions for the `build-flavours` domain features (library backup is the migration path).
///
/// The flavour is a compile-time constant of the app and the backup code in `golpo_core` has no flavour input at all
/// (the manifest holds the format version, the section ids and versions, nothing else). So the "store" and the "open"
/// flavour are two separate devices here: two library database files, two plugin keychains, two storage roots; the
/// backup file is the only thing that travels between them. The real exporter, the real importer and the library's
/// own backup sections run. The keychain is a plain map next to each database, as in
/// `test/library/backup_secret_settings_test.dart`: `golpo_core` cannot import the plugin host, which holds the real
/// secret store; `app/test/flavour/backup_migration_test.dart` runs the same three scenarios with the real host, the
/// app's sections and the real keychain double.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import '../support/playback_backup_device.dart';
import '../support/secret_scan.dart';
import '../support/zip_fixtures.dart';
import 'registry.dart';

const _key = 'flavourBackup';
const _book = 'beacon';
const _plugin = 'org.example.account';

/// Values only the keychain may hold.
const _token = 'tok-9f3a7c21-signin-TEST'; // gitleaks:allow
const _contentKey = 'ckey-5b81d0e4-content-TEST'; // gitleaks:allow
const _secrets = [_token, _contentKey];

final class _Flavours {
  final PlaybackBackupDevice store = PlaybackBackupDevice();
  final PlaybackBackupDevice open = PlaybackBackupDevice();

  /// The platform keychains: a signed-in plugin's secrets are here and nowhere else.
  final Map<String, String> storeKeychain = {};
  final Map<String, String> openKeychain = {};

  List<int>? backup;
  BackupImportResult? result;
  String? openBefore;

  static _Flavours of(ScenarioContext ctx) {
    final existing = ctx.state[_key] as _Flavours?;
    if (existing != null) return existing;
    final s = _Flavours();
    addTearDown(() async {
      await s.store.close();
      await s.open.close();
    });
    return ctx.state[_key] = s;
  }

  /// A library with a book, progress, a bookmark and a setting.
  Future<void> fillStore() async {
    await store.book(_book);
    await store.progress.setPosition(_book, 42000);
    await store.progress.flush();
    await store.mark(_book, 12000, note: 'the beacon');
    await store.settingsStore.setString('theme.mode', 'dark');
  }

  /// Signs the plugin in on the store device: tokens and keys go to the keychain only.
  void signIn() {
    storeKeychain['golpo.plugin.$_plugin.token'] = _token;
    storeKeychain['golpo.plugin.$_plugin.contentKey'] = _contentKey;
  }

  /// What the device holds in the library database, comparable.
  Future<String> dump(PlaybackBackupDevice d) async => jsonEncode({
    'books': [for (final b in await d.repo.listChildren(null)) b.id],
    'settings': await d.settingsStore.readAll(),
    'marks': await d.marks(_book),
  });
}

/// Registers the library backup migration steps.
void registerBuildFlavoursSteps(StepRegistry registry) {
  registry
    ..define('a backup exported in the store flavour', (ctx, args) async {
      final s = _Flavours.of(ctx);
      await s.fillStore();
      s.backup = await s.store.export();
    })
    ..define('it is imported in the open flavour', (ctx, args) async {
      final s = _Flavours.of(ctx);
      s.open.addAudio(_book);
      s.result = await s.open.import(s.backup!, BackupImportMode.merge);
    })
    ..define('the library appears in the open flavour', (ctx, args) async {
      final s = _Flavours.of(ctx);
      expect(s.result, isA<BackupImported>(), reason: '${s.result}');
      final books = await s.open.repo.listChildren(null);
      expect([for (final b in books) b.id], [_book]);
      expect(await s.open.settingsStore.getString('theme.mode'), 'dark');
    })
    ..define('the progress and bookmarks appear in the open flavour', (
      ctx,
      args,
    ) async {
      final s = _Flavours.of(ctx);
      expect((await s.open.progress.getProgress(_book))?.positionMs, 42000);
      expect(await s.open.marks(_book), ['12000/manual/the beacon']);
    })
    ..define('a backup exported by a library with a signed-in plugin', (
      ctx,
      args,
    ) async {
      final s = _Flavours.of(ctx);
      await s.fillStore();
      s.signIn();
      // The control: the scan must be able to find a secret that is in the bytes.
      expect(
        findSecrets(
          utf8.encode('x=${base64.encode(utf8.encode(_token))}'),
          _secrets,
        ),
        isNotEmpty,
        reason: 'the scan must be able to fail',
      );
      s.backup = await s.store.export();
    })
    ..define('the backup is inspected', (ctx, args) async {
      final s = _Flavours.of(ctx);
      // Every entry of the archive, decompressed, plus the archive as written.
      final entries = readZip(Uint8List.fromList(s.backup!));
      expect(entries, isNotEmpty);
      s.result = null;
      ctx.state['inspected'] = [
        ...findSecrets(s.backup!, _secrets),
        for (final e in entries.values) ...findSecrets(e.bytes, _secrets),
      ];
    })
    ..define('it contains no plugin secrets, tokens or content keys', (
      ctx,
      args,
    ) async {
      final s = _Flavours.of(ctx);
      expect(s.storeKeychain.values, containsAll(_secrets));
      expect(ctx.state['inspected'], isEmpty);
    })
    ..define('the plugin asks the user to sign in again', (ctx, args) async {
      final s = _Flavours.of(ctx);
      s.open.addAudio(_book);
      s.result = await s.open.import(s.backup!, BackupImportMode.merge);
      expect(s.result, isA<BackupImported>(), reason: '${s.result}');
      // Nothing of the keychain came across, and the restored library holds no secret either: the plugin has
      // no token to use and must sign in again.
      expect(s.openKeychain, isEmpty);
      final again = await s.open.export();
      expect(findSecrets(again, _secrets), isEmpty);
      for (final e in readZip(Uint8List.fromList(again)).values) {
        expect(findSecrets(e.bytes, _secrets), isEmpty, reason: e.name);
      }
    })
    ..define('a backup made by a newer app version', (ctx, args) async {
      final s = _Flavours.of(ctx);
      await s.fillStore();
      await s.open.book('mine');
      s.openBefore = await s.dump(s.open);
      // A real export whose manifest says that a newer format wrote it.
      final entries = readZip(Uint8List.fromList(await s.store.export()));
      s.backup = buildZip([
        for (final e in entries.values)
          ZipFixtureEntry(
            e.name,
            e.name == 'manifest.json'
                ? utf8.encode(
                    jsonEncode({
                      ...(jsonDecode(utf8.decode(e.bytes))
                          as Map<String, Object?>),
                      'formatVersion': backupFormatVersion + 1,
                    }),
                  )
                : e.bytes,
          ),
      ]);
    })
    ..define('the backup is imported', (ctx, args) async {
      final s = _Flavours.of(ctx);
      s.result = await s.open.tryImport(s.backup!, BackupImportMode.merge);
    })
    ..define('the import is refused with a message to update the app', (
      ctx,
      args,
    ) async {
      final s = _Flavours.of(ctx);
      expect(s.result, isA<BackupImportRefused>(), reason: '${s.result}');
      final refusal = (s.result! as BackupImportRefused).refusal;
      expect(refusal.kind, BackupRefusalKind.newerVersion);
      expect(refusal.message, backupNewerVersionMessage);
      expect(refusal.message, contains('Update Golpo'));
      expect(
        await s.dump(s.open),
        s.openBefore,
        reason: 'a refused import changes nothing',
      );
    });

  registry.define('the store flavour is running', (ctx, args) {
    throw UnimplementedError('the store flavour is running');
  });
}
