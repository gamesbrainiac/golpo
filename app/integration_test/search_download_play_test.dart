// Device journey: find a book through a plugin, download it, play it
// (bootstrap-foundation task 7.21).
//
// Through the app's own screens: type in Search, tap the LibriVox result, tap
// Download, wait until the library has the book, tap it and listen.
//
// Real on the device: the whole app in real time on the real display, the
// bundled LibriVox plugin in the native sandbox, its search, details and
// download calls, the download manager with the Dart transfer engine and the
// production connection policy (HTTPS on 443, allowlist, address and
// certificate checks), the part file, the check and the hand-over to the
// library, the library database, and SOUND: the downloaded MP3 is decoded and
// played by the real just_audio player, at volume zero whatever the app asks.
//
// Not real:
//  - the internet: the catalogue answers and the book (a made-up three second
//    MP3) come from an HTTPS server inside this process; the name lookup and
//    the socket are the test's (support/plugin_world.dart). Nothing is ever
//    asked of librivox.org or archive.org;
//  - the BACKGROUND engine: it accepts only port 443 behind the system's own
//    name lookup, which no server on the device can offer, so the bytes go
//    through the Dart engine; `background_engine_test.dart` covers what can be;
//  - audio focus and the media notification are left out on purpose, so a run
//    never pauses what the listener plays in another app;
//  - connectivity is fixed to Wi-Fi.
//
// On the host it runs through `app/test/e2e/` with the fake audio backend.
@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/updates/update_providers.dart'
    show updateReleasesRepoProvider;
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:just_audio/just_audio.dart' show PlaybackEvent, PlayerEvent;
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/shell_harness.dart';
import 'e2e/environment.dart';
import 'support/plugin_world.dart';

const _librivox = 'org.golpo.librivox';
const _title = 'The Tablet Test';
const _item = 'tablet_test_librivox';
const _file = 'tablettest_01_nobody_64kb.mp3';

/// The catalogue's record of the one made-up book: one chapter.
const _record = {
  'id': '99901',
  'title': _title,
  'description': 'Made up for the device test.',
  'url_librivox': 'https://librivox.org/the-tablet-test/',
  'url_iarchive': 'https://archive.org/details/$_item',
  'language': 'English',
  'copyright_year': '2001',
  'num_sections': '1',
  'totaltimesecs': 3,
  'authors': [
    {'id': '1', 'first_name': 'Nobody', 'last_name': 'Real'},
  ],
  'sections': [
    {
      'id': '1',
      'section_number': '1',
      'title': 'The only chapter',
      'listen_url': 'https://archive.org/download/$_item/$_file',
      'playtime': '3',
      'readers': [
        {'reader_id': '1', 'display_name': 'Nobody'},
      ],
    },
  ],
};

void _serveBook(HttpsHarness https, List<int> audio) {
  serveJson(
    https,
    'https://librivox.org/api/feed/audiobooks',
    (_) => {
      'books': [_record],
    },
  );
  // The plugin also asks archive.org's search for words inside a title when the feed gave fewer than a page (task 7.7).
  serveJson(
    https,
    'https://archive.org/advancedsearch.php',
    (_) => {
      'response': {'numFound': 0, 'start': 0, 'docs': <Object>[]},
    },
  );
  serveJson(
    https,
    'https://archive.org/metadata/$_item',
    (_) => {
      'metadata': {'identifier': _item, 'title': _title},
      'files': [
        {'name': _file, 'size': '${audio.length}', 'format': '64Kbps MP3'},
      ],
    },
  );
  https.on('https://archive.org/download/$_item/$_file', (request) {
    request.response
      ..headers.contentType = ContentType('audio', 'mpeg')
      ..contentLength = audio.length
      ..add(audio);
    return request.response.close();
  });
}

/// The real player with its volume held at zero: every volume and boost the
/// app asks for is noted and dropped.
final class _MutedPlayer implements AudioPlayerPort {
  _MutedPlayer(this._real);

  final AudioPlayerPort _real;

  @override
  Stream<PlayerEvent> get playerEventStream => _real.playerEventStream;
  @override
  PlaybackEvent get playbackEvent => _real.playbackEvent;
  @override
  bool get playing => _real.playing;
  @override
  Duration get position => _real.position;
  @override
  bool get supportsBoost => false;

  @override
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  }) async {
    await _real.setVolume(0);
    return _real.setSources(
      paths,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> addSources(List<String> paths) => _real.addSources(paths);
  @override
  Future<void> replaceSourceAt(int index, String path) =>
      _real.replaceSourceAt(index, path);
  @override
  void play() => _real.play();
  @override
  Future<void> pause() => _real.pause();
  @override
  Future<void> seek(Duration position, {required int index}) =>
      _real.seek(position, index: index);
  @override
  Future<void> setSpeed(double speed) => _real.setSpeed(speed);
  @override
  Future<void> setVolume(double volume) => _real.setVolume(0);
  @override
  Future<void> setBoostGain(double decibels) async {}
  @override
  Future<void> stop() => _real.stop();
  @override
  Future<void> dispose() => _real.dispose();
}

void main() {
  testWidgets('search, download and play a book', (tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    // The mock client of the host's test binding would answer instead.
    HttpOverrides.global = null;
    // The production transfer policy verifies with the default certificate
    // authorities; this process (never the app) also trusts the throwaway one.
    trustTestCaInThisProcess();
    final root = Directory.systemTemp.createTempSync('golpo-search-');
    addTearDown(() => root.deleteSync(recursive: true));
    final https = (await tester.runAsync(HttpsHarness.start))!;
    addTearDown(https.close);
    _serveBook(
      https,
      File('../packages/golpo_core/test/fixtures/audio/chapters.mp3')
          .readAsBytesSync(),
    );

    // Sound: the real player on the device, the fake one with its clock on the
    // host, where there is no player.
    final hostClock = FakeClock();
    final AudioBackend backend = onTestCopy
        ? JustAudioBackend(
            createPlayer: () =>
                _MutedPlayer(JustAudioPlayerPort(android: Platform.isAndroid)),
            configureSession: () async {},
          )
        : FakeAudioBackend(
            hostClock,
            defaultDuration: const Duration(seconds: 3),
          );
    final store = themeStore();
    late final LibraryDatabase database;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(store),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          updateReleasesRepoProvider.overrideWithValue(null),
          storageRootProvider.overrideWith(
            (ref) async => AppStorageRoot(root.path),
          ),
          // Opened as the app opens it, but closed by the test after the scope
          // is gone: nothing may still be writing then.
          libraryDatabaseProvider.overrideWith((ref) async {
            await ref.watch(firstFrameProvider.future);
            return database = await ref.read(libraryDatabaseOpenerProvider)(
              AppStorageRoot(root.path),
            );
          }),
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
                ),
          ),
          downloadsOptionsProvider.overrideWithValue(
            DownloadsOptions(
              transferPolicy: SecureTransferPolicy(
                resolver: https.resolver,
                connector: https.connector,
              ),
            ),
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
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await until(
      tester,
      'the plugins start',
      () => container.read(pluginHostProvider).hasValue,
    );

    // ---- search
    await tester.tap(find.byKey(navItemKey('Search')));
    await until(
      tester,
      'the Search tab',
      () => find.byKey(searchFieldKey).evaluate().isNotEmpty,
    );
    await tester.enterText(find.byKey(searchFieldKey), _title);
    final result = find.byKey(searchResultKey(_librivox, '99901'));
    await until(tester, 'the result', () => result.evaluate().isNotEmpty);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await picture('search');

    // ---- download
    await tester.ensureVisible(result);
    await tester.tap(result);
    final download = find.byKey(pluginBookPrimaryKey);
    await until(tester, 'the book page', () => download.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.ensureVisible(download);
    await tester.tap(download);
    final repository = (await tester.runAsync(
      () => container.read(libraryRepositoryProvider.future),
    ))!;
    var books = const <LibraryBook>[];
    await until(tester, 'the library has the book', () async {
      books = (await tester.runAsync(() => allLibraryBooks(repository)))!;
      return books.isNotEmpty;
    });
    expect(books.single.title, _title);
    expect(
      https.requestsTo('archive.org').where((r) => r.path.endsWith('.mp3')),
      hasLength(1),
      reason: 'the file was fetched once, from the server in this process',
    );
    await picture('downloaded');

    // ---- play
    await tester.tap(find.byKey(navItemKey('Library')));
    final row = find.descendant(
      of: find.byType(BookRow),
      matching: find.text(_title),
    );
    await until(tester, 'the library row', () => row.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await until(
      tester,
      'the player',
      () => find.byKey(playerPlayPauseKey).evaluate().isNotEmpty,
    );
    PlaybackState state() =>
        container.read(playbackEngineProvider).requireValue.state;
    await until(tester, 'one second of the book is played', () {
      if (!onTestCopy) hostClock.advance(const Duration(milliseconds: 100));
      return state().position >= const Duration(seconds: 1);
    });
    await picture('playing');
    expect(state().error, isNull);
    await until(tester, 'the book ends', () {
      if (!onTestCopy) hostClock.advance(const Duration(milliseconds: 100));
      return state().status == PlaybackStatus.completed;
    });

    // ---- close: the player saves, the pipeline and the host shut down
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump(const Duration(seconds: 1));
    hostClock.cancelAllTimers();
    await tester.runAsync(database.close);
  });
}
