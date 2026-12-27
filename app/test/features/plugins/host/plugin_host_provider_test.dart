// The plugin host in the app (task 8.5 of add-plugin-runtime; design
// "App wiring", W1, W2, W5, W6): built from the real platform pieces, started
// after the library database, a failure as data, disposed with its provider,
// and never in the way of the first frame or the library.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show bundledPluginIds;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../support/device_fixtures.dart';
import '../../../support/library_harness.dart';
import '../../../support/shell_harness.dart';
import '../../../support/test_only_app_bundle.dart';

final _bundledIds = [...bundledPluginIds]..sort();

/// A presenter that never shows anything (no plugin signs in here).
final class _NoSheets implements SignInPresenter {
  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.unavailable;

  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => const SignInSheetUnavailable('test');
}

/// A temp storage root with a library database opened like the app's (the
/// app's feature registry, so the plugin tables exist).
Future<(Directory, LibraryDatabase)> _storage() async {
  final dir = Directory.systemTemp.createTempSync('golpo-plugin-host-');
  final container = ProviderContainer();
  final db = openLibraryDatabase(
    p.join(dir.path, AppStorageRoot.databaseFileName),
    features: container.read(libraryFeatureRegistryProvider),
    executor: NativeDatabase.new,
  );
  container.dispose();
  addTearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  return (dir, db);
}

PluginHost _appHost(
  LibraryDatabase db,
  Directory root, {
  AssetBundle? bundle,
  bool productBuild = false,
  List<String>? problems,
}) => buildAppPluginHost(
  database: db,
  root: root,
  bundle: bundle,
  presenter: _NoSheets(),
  appVersion: '9.9.9',
  secureStore: InMemorySecureKeyValueStore(),
  productBuild: productBuild,
  // Both editions run this file; what each does at its first start is in
  // `test/flavour/first_start_test.dart`.
  bundledPlugins: BundledPluginMode.seed,
  onProblem: (message, [error, stack]) => problems?.add(message),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildAppPluginHost', () {
    test('a debug build starts and can seed the bundled plugins', () async {
      final (dir, db) = await _storage();
      final root = Directory(p.join(dir.path, pluginInstallDirectoryName));
      final host = _appHost(db, root);
      addTearDown(host.dispose);

      final handle = await host.start();

      expect(handle, isA<PluginHostReady>());
      final ready = handle as PluginHostReady;
      for (final id in _bundledIds) {
        expect(ready.seeding?.of(id)?.status, BundledSeedStatus.installed);
      }
      final installed = await host.installed.all();
      expect(
        [for (final plugin in installed) plugin.pluginId]..sort(),
        _bundledIds,
      );
      expect(root.existsSync(), isTrue);
    });

    test('a release build with the TEST ONLY key is unavailable and installs '
        'nothing', () async {
      final (dir, db) = await _storage();
      final root = Directory(p.join(dir.path, pluginInstallDirectoryName));
      final host = _appHost(
        db,
        root,
        bundle: TestOnlyAppBundle(),
        productBuild: true,
      );
      addTearDown(host.dispose);

      final handle = await host.start();

      expect(handle, isA<PluginHostUnavailable>());
      expect(
        (handle as PluginHostUnavailable).reason,
        'Built-in plugins are not signed for release',
      );
      expect(root.existsSync(), isFalse);
      final installs = await db
          .customSelect('SELECT COUNT(*) AS n FROM plugin_installs')
          .getSingle();
      expect(installs.read<int>('n'), 0);
      // The library is untouched and usable.
      final repository = DriftLibraryRepository(db);
      await repository.createBook(
        const NewBook(
          title: 'Aranyak',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: 1000)],
        ),
      );
      expect(await repository.listChildren(null), hasLength(1));
    });
  });

  group('pluginHostProvider', () {
    test('starts on the open database under <support>/plugins/ and is '
        'disposed with the provider', () async {
      final (dir, db) = await _storage();
      final container = ProviderContainer(
        overrides: [
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(dir.path),
          ),
          libraryDatabaseProvider.overrideWith((ref) async => db),
          pluginHostBuilderProvider.overrideWithValue(_appHost),
        ],
      );

      final handle = await container.read(pluginHostProvider.future);

      expect(handle, isA<PluginHostReady>());
      final host = (handle as PluginHostReady).host;
      expect(host.gateway, isNotNull);
      expect(
        Directory(p.join(dir.path, pluginInstallDirectoryName)).listSync(),
        isNotEmpty,
      );

      container.dispose();
      expect(() => host.gateway, throwsStateError);
    });

    test(
      'a library database that cannot open is a reason, not an error',
      () async {
        final container = ProviderContainer(
          overrides: [
            storageRootProvider.overrideWith(
              (ref) async => const AppStorageRoot('/unused'),
            ),
            libraryDatabaseProvider.overrideWith(
              (ref) async => throw StateError('corrupt'),
            ),
          ],
          retry: (_, _) => null,
        );
        addTearDown(container.dispose);

        final handle = await container.read(pluginHostProvider.future);

        expect(handle, isA<PluginHostUnavailable>());
        expect((handle as PluginHostUnavailable).reason, startFailedReason);
      },
    );

    test('the sign-in sheets go on the root navigator', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(signInNavigatorKeyProvider),
        same(container.read(rootNavigatorKeyProvider)),
      );
    });
  });

  testWidgets('the host starts after the first frame and the database, and '
      'a failed start leaves the library usable', (tester) async {
    applyDevice(tester);
    final events = <String>[];
    tester.binding.addPostFrameCallback((_) => events.add('first-frame-drawn'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storageRootProvider.overrideWith((ref) async {
            events.add('storage-root-read');
            return const AppStorageRoot('/unused');
          }),
          libraryDatabaseOpenerProvider.overrideWithValue((root) async {
            events.add('database-opened');
            return testLibrary.db;
          }),
          audioBackendProvider.overrideWith(
            (ref) => FakeAudioBackend(FakeClock()),
          ),
          playbackEngineProvider.overrideWith(
            (ref) => Completer<PlaybackEngine>().future,
          ),
          pluginHostBuilderProvider.overrideWithValue((database, root) {
            events.add('plugin-host-built');
            return PluginHost(
              database: database,
              root: root,
              firstPartyKeys: () async => throw StateError('no keys'),
              revocationList: () async => null,
              catalog: const _NoBundledPlugins(),
              secureStore: InMemorySecureKeyValueStore(),
              signInPresenter: _NoSheets(),
              signInFlavour: SignInFlavour.open,
              appVersion: '9.9.9',
            );
          }),
        ],
        child: const PluginHostStarter(child: GolpoApp()),
      ),
    );

    // The first frame is the Library; nothing of the host ran before it.
    expect(screenHeading('Library'), findsOneWidget);
    expect(events.first, 'first-frame-drawn');

    await tester.pumpAndSettle();
    expect(events, [
      'first-frame-drawn',
      'storage-root-read',
      'database-opened',
      'plugin-host-built',
    ]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final handle = container.read(pluginHostProvider).value;
    expect(handle, isA<PluginHostUnavailable>());
    expect((handle as PluginHostUnavailable).reason, keysUnreadableReason);
    // The library still works.
    expect(find.byKey(libraryEmptyStateKey), findsOneWidget);
    await testLibrary.ready;
    await testLibrary.addBook('Aranyak');
    await tester.pumpAndSettle();
    expect(find.text('Aranyak'), findsWidgets);
  });
}

final class _NoBundledPlugins implements BundledPluginCatalog {
  const _NoBundledPlugins();

  @override
  Future<List<BundledPluginPackage>> packages() async => const [];

  @override
  Future<Set<String>> reservedIds() async => const {};
}
