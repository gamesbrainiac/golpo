// Integration journey of playback (add-playback task 6.1).
//
// One listener's evening, through the REAL code path on the host: the real
// import pipeline (copy, tag and chapter reading) of a three-chapter fixture
// book into a real storage folder, a real library database FILE, the real
// player controller, sleep timer, bookmark service and screens, and the
// real restore of the last book when the app starts again. Only the audio
// backend with its clock and the file picker are fakes.
//
//   1. import `chapters.m4b` ("The Hobbit", chapters at 0 s, 1 s and 2.25 s of
//      its 3 s) through the library's Add books flow,
//   2. tap the book: it plays from the start, in chapter 1,
//   3. skip to the next chapter: the player says chapter 2,
//   4. set the sleep timer to the end of the chapter and let the audio run:
//      playback stops by itself at the chapter's end (2.25 s) and does not
//      go on into chapter 3,
//   5. add a bookmark there (the notification's Add bookmark path, the
//      bookmark service; the sheet has no add button) and see it in the
//      bookmark sheet,
//   6. restart the app (a new provider scope and a new database handle on the
//      same file, a new backend: a killed process), see the book in the mini
//      player paused at the saved place, its bookmark still listed, and
//      play on from that place.
//
// The file is under `integration_test/` as the task names it, but it is a
// plain widget test (fake time, no emulator, no simulator). `flutter test
// integration_test/...` would take a connected device for it, so it runs on
// the host through `test/features/player/playback_journey_test.dart`, which
// `make test` and the gate pick up:
//
//   cd app && fvm flutter test test/features/player/playback_journey_test.dart
//
// On a device it is the journey "playback" of `make e2e-android`
// (docs/device-tests.md), with the same fakes.
//
// What only a device proves: real audio out of the speaker, playing on with
// the screen off or the app in the background, the media notification and the
// lock screen, a real process kill.
@Tags(['player-ui'])
@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/delete_book.dart'
    show libraryFileSystemProvider;
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/features/player/sleep_timer_sheet.dart';
import 'package:golpo/features/settings/app_info.dart' show appInfoProvider;
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo/platform/incoming_files/incoming_files_provider.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../test/support/external_link_launcher_override.dart';
import '../test/support/fake_connectivity_source.dart';
import '../test/support/import_harness.dart';
import '../test/support/library_harness.dart';
import '../test/support/shell_harness.dart';

/// The fixture's chapters, from `generate-chapters.sh`: the titles and where
/// each starts in the one file of three seconds.
const _chapterTitles = ['An Unexpected Party', 'Roast Mutton', 'A Short Rest'];
const _chapterStartMs = [0, 1000, 2250];

/// One run of the app over one storage folder: [open] starts it (a fresh
/// provider scope, a fresh backend and clock, as after a kill), [close] ends it.
final class _Run {
  _Run(this.tester, this.root, this.rig);

  final WidgetTester tester;
  final Directory root;
  final ImportTestRig rig;

  late LibraryDatabase db;
  late FakeClock clock;
  late FakeAudioBackend backend;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

  PlaybackEngine get engine =>
      container.read(playbackEngineProvider).requireValue;

  Future<T> real<T>(Future<T> Function() body) async =>
      (await tester.runAsync(body)) as T;

  /// Opens the database file of [root] with a foreground executor after the
  /// real migration runner has prepared it in real time.
  Future<LibraryDatabase> _openDatabase() => real(() async {
    final registry = ProviderContainer();
    final features = registry.read(libraryFeatureRegistryProvider);
    registry.dispose();
    final db = openLibraryDatabase(
      '${root.path}/${AppStorageRoot.databaseFileName}',
      features: features,
      executor: NativeDatabase.new,
    );
    await db.customSelect('SELECT 1').get();
    return db;
  });

  /// Starts the app on [root]. The backend's files last three seconds, like
  /// the fixture.
  Future<void> open() async {
    db = await _openDatabase();
    clock = FakeClock();
    backend = FakeAudioBackend(
      clock,
      defaultDuration: const Duration(seconds: 3),
      maxVolume: 2,
    );
    final store = themeStore();
    final initialMode = await loadThemeMode(store);
    final shared =
        libraryOverrides(
          database: libraryDatabaseProvider.overrideWith((ref) async => db),
          storagePath: root.path,
        ).where(
          (o) =>
              o.origin != libraryFileSystemProvider &&
              o.origin != audioBackendProvider &&
              o.origin != playbackClockProvider,
        );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          themeModeStoreProvider.overrideWithValue(store),
          initialThemeModeProvider.overrideWithValue(initialMode),
          appInfoProvider.overrideWithValue(testAppInfo),
          quietConnectivityOverride(),
          quietExternalLinkLauncherOverride(),
          ...shared,
          // The real file system: the book is copied and read for real.
          libraryFileSystemProvider.overrideWithValue(
            const IoImportFileSystem(),
          ),
          audioBackendProvider.overrideWithValue(backend),
          playbackClockProvider.overrideWithValue(clock),
          filePickerGatewayProvider.overrideWithValue(rig.picker),
          documentAccessProvider.overrideWithValue(rig.documents),
          incomingFilesProvider.overrideWithValue(rig.incoming),
        ],
        child: const GolpoApp(),
      ),
    );
    await settle(4);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    clock.cancelAllTimers();
    await real(db.close);
  }

  /// Real time for files and isolates, then frames.
  Future<void> settle([int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// [ms] of audio time with the player running, in steps of 250 ms.
  Future<void> advance(int ms) async {
    for (var left = ms; left > 0; left -= 250) {
      clock.advance(Duration(milliseconds: left < 250 ? left : 250));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(2);
  }

  /// Taps [key] and lets the engine's work and the frames finish.
  Future<void> tap(Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await settle();
  }

  PlaybackState get state => engine.state;

  /// What the player screen shows as the current chapter.
  String get chapterShown => tester
      .widget<Text>(
        find
            .descendant(
              of: find.byKey(playerChapterButtonKey),
              matching: find.byType(Text),
            )
            .first,
      )
      .data!;

  Future<List<Bookmark>> bookmarks(String bookId) => real(
    () async => DriftBookmarkStore(db).list(bookId).then((rows) => rows),
  );
}

void main() {
  testWidgets('import, play, chapter, sleep, bookmark, restart and resume', (
    tester,
  ) async {
    // The test library of the shared harness is a second (in-memory) database.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final root = Directory.systemTemp.createTempSync('golpo-journey-');
    addTearDown(() => root.deleteSync(recursive: true));
    final rig = ImportTestRig();
    final run = _Run(tester, root, rig);

    // ---- 1. import the multi-chapter book through the real pipeline
    await run.open();
    rig.picker.nextFiles = [('chapters.m4b', 'chapters.m4b')];
    await runImport(tester, () async {
      await tester.tap(find.byKey(importAddButtonKey));
      // Without a folder picker the button opens the file picker itself.
      await tester.pump(const Duration(milliseconds: 100));
    });
    expect(find.text('1 book imported'), findsOneWidget);
    final titles = [
      for (final r in tester.widgetList<BookRow>(find.byType(BookRow))) r.title,
    ];
    expect(titles, ['The Hobbit'], reason: 'the title read from the file');

    // ---- 2. play it
    await tester.tap(find.text('The Hobbit'));
    await run.settle();
    expect(find.byKey(playerCoverKey), findsOneWidget, reason: 'player open');
    final bookId = run.state.bookId!;
    expect(run.state.status, PlaybackStatus.playing);
    expect(run.state.chapterCount, 3, reason: 'chapters read from the file');
    expect(run.state.chapterIndex, 0);
    expect(run.chapterShown, _chapterTitles[0]);
    await run.advance(500);
    expect(run.state.position.inMilliseconds, closeTo(500, 100));

    // ---- 3. next chapter
    await run.tap(playerNextChapterKey);
    expect(run.state.chapterIndex, 1);
    expect(run.state.position.inMilliseconds, closeTo(_chapterStartMs[1], 50));
    expect(run.chapterShown, _chapterTitles[1]);
    expect(run.state.status, PlaybackStatus.playing);

    // ---- 4. sleep at the end of the chapter: playback stops by itself
    await run.tap(playerSleepTimerKey);
    await tester.tap(find.byKey(sleepEndOfChapterKey));
    await run.settle();
    final timer = run.container.read(sleepTimerProvider).requireValue;
    expect(timer.state.mode, SleepTimerMode.endOfChapter);
    expect(timer.state.isRunning, isTrue);
    await run.advance(600);
    expect(run.state.status, PlaybackStatus.playing, reason: 'not yet');
    await run.advance(1200);
    expect(run.state.status, PlaybackStatus.paused, reason: 'slept');
    expect(timer.state.isRunning, isFalse);
    final sleptAt = run.state.position;
    expect(sleptAt.inMilliseconds, closeTo(_chapterStartMs[2], 100));
    await run.advance(1000);
    expect(run.state.position, sleptAt, reason: 'it stays where it stopped');

    // ---- 5. bookmark
    final service = await run.container.read(bookmarkServiceProvider.future);
    final added = await run.real(
      () => service.add(bookId, sleptAt.inMilliseconds, note: 'Dwarves'),
    );
    await run.settle();
    await run.tap(playerBookmarksKey);
    expect(find.byType(BookmarkSheet), findsOneWidget);
    expect(find.byKey(bookmarkRowKey(added.bookmark.id)), findsOneWidget);
    expect(find.text('Dwarves'), findsOneWidget);
    final stored = await run.bookmarks(bookId);
    expect(stored.where((b) => b.note == 'Dwarves'), hasLength(1));

    // ---- 6. restart on the same database and resume
    final savedPosition = await run.real(
      () => run.container
          .read(playbackStoreProvider.future)
          .then((s) async => (await s.load(bookId))!.positionMs),
    );
    await run.close();
    final next = _Run(tester, root, rig);
    await next.open();
    await next.settle(6);
    expect(find.byKey(miniPlayerKey), findsOneWidget, reason: 'resume card');
    expect(next.state.bookId, bookId);
    expect(next.state.status, PlaybackStatus.ready, reason: 'no autoplay');
    expect(next.state.position.inMilliseconds, savedPosition);
    expect(next.state.chapterIndex, 2);
    expect(next.backend.callsNamed('play'), isEmpty);
    final again = await next.bookmarks(bookId);
    expect(again.map((b) => b.id), contains(added.bookmark.id));
    expect(again.firstWhere((b) => b.id == added.bookmark.id).note, 'Dwarves');
    await next.tap(miniPlayerOpenKey);
    await next.tap(playerBookmarksKey);
    expect(find.byKey(bookmarkRowKey(added.bookmark.id)), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await next.settle();
    await next.tap(playerPlayPauseKey);
    expect(next.state.status, PlaybackStatus.playing);
    await next.advance(250);
    expect(
      next.state.position,
      greaterThan(sleptAt - const Duration(seconds: 1)),
    );
    expect(next.state.chapterIndex, 2);
    await next.close();
  });
}
