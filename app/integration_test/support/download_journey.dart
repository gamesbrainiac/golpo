// The app as the download journeys run it: the whole app in one provider
// scope, its real plugin host and download pipeline, and in place of the
// world outside what a journey can control. Everything the app keeps lies in
// one temporary folder, so [DownloadJourney.close] followed by another
// [DownloadJourney.launch] is a new start of the app over the same files.
//
// What a journey can change while the app runs:
//  - [DownloadJourney.https]: the servers (catalogue, store, files);
//  - [DownloadJourney.network]: what the device says about its connection;
//  - [DownloadJourney.freeSpace]: what the device says about its storage;
//  - [DownloadJourney.partFiles]: the disk the downloads are written to.
//
// [DownloadJourney.kill] ends the app without a chance to put anything in
// order.
//
// With [MockStoreAccess] the outside is the repository's mock store instead: a
// journey on an emulator then replaces nothing but the sound, and its files
// are the test copy's own (Android's download engine writes nowhere else).
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/transfer_engine_selection.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/listening_controller.dart'
    show listeningSwitchShownProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/updates/update_providers.dart'
    show updateReleasesRepoProvider;
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:path/path.dart' as p;

import '../../test/support/external_link_launcher_override.dart';
import '../../test/support/fake_connectivity_source.dart';
import '../../test/support/shell_harness.dart';
import '../e2e/environment.dart';
import 'mock_store_access.dart';
import 'muted_player.dart';
import 'plugin_world.dart';

/// One journey's app and the world around it.
final class DownloadJourney {
  DownloadJourney._(
    this.tester,
    this.root,
    this.https,
    this.fileLength,
    this.mockStore,
    this._soundInRealTime,
  );

  /// Prepares the world; nothing of the app runs until [launch]. On the host
  /// every audio file sounds for [fileLength]; on a device it is decoded.
  /// With [mockStore] the app talks to the mock store and not to [https].
  /// [soundInRealTime]: on the host too the sound plays by the real clock, not
  /// only during [listenUntil].
  static Future<DownloadJourney> start(
    WidgetTester tester, {
    required Duration fileLength,
    bool soundInRealTime = false,
    MockStoreAccess? mockStore,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // The mock client of the host's test binding would answer instead.
    HttpOverrides.global = null;
    // The production transfer policy verifies with the default certificate
    // authorities; this process (never the app) also trusts the throwaway one.
    // (An emulator trusts the mock store by its build alone.)
    switch (mockStore) {
      case null:
        trustTestCaInThisProcess();
      case MockStoreFromHost():
        mockStore.trustInThisProcess();
      case MockStoreFromEmulator():
    }
    final Directory root;
    if (mockStore is MockStoreFromEmulator) {
      // Never deleted here: it also holds what the test command reads.
      final own = (await tester.runAsync(AppStorageRoot.resolve))!;
      root = Directory(own.path);
    } else {
      root = Directory.systemTemp.createTempSync('golpo-download-');
      addTearDown(() => root.deleteSync(recursive: true));
    }
    final https = (await tester.runAsync(HttpsHarness.start))!;
    addTearDown(https.close);
    return DownloadJourney._(
      tester,
      root,
      https,
      fileLength,
      mockStore,
      soundInRealTime,
    );
  }

  final WidgetTester tester;

  /// The app's storage root.
  final Directory root;
  final HttpsHarness https;
  final Duration fileLength;
  final MockStoreAccess? mockStore;
  final bool _soundInRealTime;

  /// The device's connection: Wi-Fi until a journey says otherwise.
  final network = FakeConnectivitySource();

  /// The device's storage; null: unknown, which never blocks a download. Read
  /// at [launch].
  DownloadFreeSpaceProbe? freeSpace;

  /// The disk under the part files. Read at [launch].
  PartFileSystem partFiles = const IoPartFileSystem();

  /// Wraps the hand-over of a finished download to the library. Read at
  /// [launch].
  AddCompletedDownload Function(AddCompletedDownload library)? interceptHandoff;

  /// Checks and converts the companion texts; null: the app's own. Read at
  /// [launch].
  TextIngestWorker? textWorker;

  /// The secure store of the plugin host: in memory, so that no key or token
  /// of a journey is left in the device's own (`plugin-journey` is the one
  /// about that). It outlives [close], as the device's does.
  final SecureKeyValueStore secureStore = InMemorySecureKeyValueStore();

  late FakeClock _hostClock;
  late AudioBackend _audio;
  List<String> Function() _playerCalls = () => const [];
  late LibraryDatabase _database;
  late ProviderContainer _container;

  /// The app's own providers, for what no screen shows.
  ProviderContainer get container => _container;

  /// What the player does now.
  PlaybackState get playback =>
      container.read(playbackEngineProvider).requireValue.state;

  /// The player under the app's engine since the last [launch].
  AudioBackend get audio => _audio;

  /// What [audio] was told to do since the last [launch], by name and in order:
  /// `load` or `setSources`, `play`, `pause`, `seek` and so on.
  List<String> get playerCalls => _playerCalls();

  /// Starts the app and waits for its plugins: the app's own or, with [own],
  /// the journey's.
  Future<void> launch({JourneyPlugins? own, SignInPresenter? signIn}) async {
    final store = mockStore;
    // The app's own connections, engine and sign-in page.
    final asInstalled = store is MockStoreFromEmulator;
    // Sound: the real player on the device, the fake one with its clock on
    // the host, where there is no player.
    final clock = _hostClock = FakeClock();
    final AudioBackend backend;
    if (onTestCopy) {
      final calls = <String>[];
      _playerCalls = () => calls;
      backend = JustAudioBackend(
        createPlayer: () => MutedPlayer(
          JustAudioPlayerPort(android: Platform.isAndroid),
          onCall: calls.add,
        ),
        configureSession: () async {},
      );
    } else {
      final fake = FakeAudioBackend(
        _soundInRealTime ? const SystemClock() : clock,
        defaultDuration: fileLength,
      );
      _playerCalls = () => [for (final c in fake.calls) c.name];
      backend = fake;
    }
    _audio = backend;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(themeStore()),
          appInfoProvider.overrideWithValue(testAppInfo),
          // Golpo's question about listening belongs to the journey "listening".
          listeningSwitchShownProvider.overrideWithValue(false),
          if (!asInstalled)
            platformConnectivityProvider.overrideWith((ref) {
              final platform = PlatformConnectivity(
                source: network,
                clock: const SystemClock(),
              );
              unawaited(platform.start());
              ref.onDispose(() => unawaited(platform.dispose()));
              return platform;
            }),
          quietExternalLinkLauncherOverride(),
          updateReleasesRepoProvider.overrideWithValue(null),
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(root.path),
          ),
          // Opened as the app opens it, but closed by [close] after the scope
          // is gone: nothing may still be writing then.
          libraryDatabaseProvider.overrideWith((ref) async {
            await ref.watch(firstFrameProvider.future);
            return _database = await ref.read(libraryDatabaseOpenerProvider)(
              AppStorageRoot(root.path),
            );
          }),
          if (store is MockStoreFromHost)
            ...store.overrides(secureStore)
          else if (!asInstalled)
            pluginHostBuilderProvider.overrideWith(
              (ref) =>
                  (database, directory) => journeyPluginHost(
                    database: database,
                    root: directory,
                    https: https,
                    library: DriftLibraryRepository(
                      database,
                      features: ref.read(libraryFeatureRegistryProvider),
                    ),
                    storageRoot: AppStorageRoot(root.path),
                    own: own,
                    signIn: signIn,
                    secureStore: secureStore,
                  ),
            ),
          // The journeys choose the Dart engine on purpose (the native engine
          // is on by default on Android, task 3.45, and takes only port 443
          // behind the system's own name lookup).
          if (!asInstalled)
            nativeTransferEngineBuilderProvider.overrideWithValue(null),
          if (!asInstalled)
            downloadsOptionsProvider.overrideWithValue(
              DownloadsOptions(
                transferPolicy: store is MockStoreFromHost
                    ? store.transferPolicy
                    : SecureTransferPolicy(
                        resolver: https.resolver,
                        connector: https.connector,
                      ),
                freeSpace: freeSpace,
                partFiles: partFiles,
                interceptHandoff: interceptHandoff,
              ),
            ),
          companionTextOptionsProvider.overrideWithValue(
            CompanionTextOptions(worker: textWorker),
          ),
          audioBackendProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(backend.dispose()));
            return backend;
          }),
          audioSessionPortProvider.overrideWithValue(null),
          mediaSessionConnectorProvider.overrideWithValue((_) async => null),
          notificationPermissionAskProvider.overrideWithValue(() async {}),
        ],
        child: const PluginHostStarter(
          child: DownloadsStarter(child: GolpoApp()),
        ),
      ),
    );
    _container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await until(
      tester,
      'the plugins start',
      () => container.read(pluginHostProvider).hasValue,
    );
    final handle = container.read(pluginHostProvider).requireValue;
    expect(handle, isA<PluginHostReady>(), reason: '$handle');
  }

  /// Every book of the library.
  Future<List<LibraryBook>> books() async => (await tester.runAsync(
    () async =>
        allLibraryBooks(await container.read(libraryRepositoryProvider.future)),
  ))!;

  /// Every entry of the download queue, finished ones too.
  Future<List<DownloadEntry>> downloads() async => (await tester.runAsync(
    () async =>
        (await container.read(downloadsObservedStoreProvider.future)).queue(),
  ))!;

  /// Waits until [done] while the book plays: on a device in real time, on
  /// the host by moving the fake player's clock.
  Future<void> listenUntil(String what, bool Function() done) =>
      until(tester, what, () {
        if (!onTestCopy) _hostClock.advance(const Duration(milliseconds: 100));
        return done();
      });

  /// Ends the app: the player saves, the pipeline stops (part files stay) and
  /// the plugins shut down, each waited for, before the screens go away.
  Future<void> close() async {
    await tester.runAsync(() async {
      if (container.read(playbackEngineProvider.exists)) {
        await container.read(playbackEngineProvider).value?.dispose();
      }
      await container.read(downloadsCompositionProvider).value?.dispose();
      if (container.read(pluginHostProvider).value case PluginHostReady(
        :final host,
      )) {
        await host.dispose();
      }
    });
    await tester.pumpWidget(const SizedBox.shrink());
    _hostClock.cancelAllTimers();
    await tester.runAsync(() async {
      // What the screens were still reading ends first, or it fails against a
      // closed database: answers come in order, so one round outlasts one
      // query of each reader, and a reader asks for a few in a row.
      for (var round = 0; round < 10; round++) {
        await _database.customSelect('SELECT 1').get();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await _database.close();
    });
  }

  /// Kills the app: the next [launch] finds the database and the files exactly
  /// as they were at this moment. A process cannot be killed inside itself, so
  /// the storage root is copied first (inside a transaction: no write is half
  /// done), and the copy takes the root's place once the running app is gone.
  /// Nothing that app still does on its way out reaches the next one.
  Future<void> kill() async {
    final left = Directory('${root.path}-left');
    addTearDown(() {
      if (left.existsSync()) left.deleteSync(recursive: true);
    });
    await tester.runAsync(
      () => _database.transaction(() async => _copy(root, left)),
    );
    await close();
    root.deleteSync(recursive: true);
    left.renameSync(root.path);
  }

  static void _copy(Directory from, Directory to) {
    to.createSync();
    for (final entity in from.listSync(followLinks: false)) {
      final target = p.join(to.path, p.basename(entity.path));
      switch (entity) {
        case Directory():
          _copy(entity, Directory(target));
        case File():
          entity.copySync(target);
          File(target).setLastModifiedSync(entity.lastModifiedSync());
        default:
          throw StateError('neither a file nor a folder: ${entity.path}');
      }
    }
  }
}
