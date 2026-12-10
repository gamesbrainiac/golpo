// Restore after process death (PLY-208): the app wiring of golpo_core's
// PlaybackRestorer. The policy table itself is tested in golpo_core
// (test/playback/playback_restorer_test.dart); the first-frame order in
// test/startup_test.dart; the scenarios in
// features/playback-background/restore-*.feature.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_restore.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/library_checks.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/restore_harness.dart';
import '../../support/shell_harness.dart';

const _book = 'book';
const _hour = Duration(hours: 1);

/// A process started by the media service: a fresh engine on the fakes, a
/// store with the book the killed process paused at 10:00 at 1.5x, and a
/// fresh audio_service handler.
final class _Process {
  _Process() {
    source.add(
      const PlayableBook(
        id: _book,
        title: 'Dune',
        files: [
          PlayableFile(index: 0, location: '/books/1.mp3', duration: _hour),
        ],
      ),
    );
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
      settings: settings,
      activateSession: session.activate,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final backend = FakeAudioBackend(clock, defaultDuration: _hour);
  late final store = FakePlaybackStore(clock, {_book: _hour.inMilliseconds});
  final settings = InMemoryPlaybackSettingsStore();
  final session = FakeAudioSessionPort();
  final permission = FakeNotificationPermissionPort(
    NotificationPermissionStatus.denied,
  );
  late final PlaybackEngine engine;
  late final handler = GolpoAudioHandler(
    platform: MediaSessionPlatform.android,
    clock: clock,
  );

  Future<void> killedWhilePausedAt(Duration at, {double speed = 1.5}) async {
    await store.recordPlayed(_book);
    await store.savePosition(_book, at.inMilliseconds);
    await store.setSpeed(_book, speed);
    await store.recordPause(_book);
  }

  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWith((ref) async => engine),
        playbackStoreProvider.overrideWith((ref) async => store),
        playbackSettingsStoreProvider.overrideWith((ref) async => settings),
        audioSessionPortProvider.overrideWithValue(session),
        notificationPermissionPortProvider.overrideWithValue(permission),
        mediaSessionConnectorProvider.overrideWithValue((engine) async {
          await handler.attach(engine);
          return handler;
        }),
      ],
    );
    addTearDown(() async {
      container.dispose();
      clock.cancelAllTimers();
    });
    return container;
  }
}

/// A store whose "last played" read fails, like a locked database; the rest
/// is the test library's real store.
final class _LastPlayedFails implements PlaybackStore {
  _LastPlayedFails(this.inner);

  final PlaybackStore inner;

  @override
  Future<String?> lastPlayedBookId() async =>
      throw StateError('database is locked');

  @override
  Future<SavedPlayback?> load(String bookId) => inner.load(bookId);

  @override
  Future<void> flush() => inner.flush();

  @override
  Future<void> markFinished(String bookId) => inner.markFinished(bookId);

  @override
  Future<void> markUnfinished(String bookId) => inner.markUnfinished(bookId);

  @override
  Future<void> recordPause(String bookId) => inner.recordPause(bookId);

  @override
  Future<void> recordPlayed(String bookId) => inner.recordPlayed(bookId);

  @override
  Future<void> savePosition(String bookId, int positionMs) =>
      inner.savePosition(bookId, positionMs);

  @override
  Future<void> setSpeed(String bookId, double? speed) =>
      inner.setSpeed(bookId, speed);
}

void main() {
  group('headless start by a media press (Android)', () {
    test('the press that woke the app plays the last book from its saved '
        'position and speed', () async {
      final process = _Process();
      await process.killedWhilePausedAt(const Duration(minutes: 10));
      // audio_service hands the queued press to the handler as soon as
      // `AudioService.init` created it: before any engine is attached.
      await process.handler.play();
      expect(process.engine.state.status, PlaybackStatus.idle);

      final container = process.container();
      expect(
        await container.read(playbackRestoreProvider.future),
        RestoreOutcome.restored,
      );
      await pumpEventQueue();

      final state = process.engine.state;
      expect(state.bookId, _book);
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, const Duration(minutes: 10));
      expect(state.speed, 1.5);
      expect(process.backend.status.isSounding, isTrue);
      expect(process.handler.playbackState.value.playing, isTrue);
    });

    test('after a restore, interruptions, buttons and the permission policy '
        'are live', () async {
      final process = _Process();
      await process.killedWhilePausedAt(const Duration(minutes: 10));
      final container = process.container();
      await container.read(playbackRestoreProvider.future);
      await pumpEventQueue();
      // Restored paused; nothing asked yet (asking waits for playback).
      expect(process.engine.state.status, PlaybackStatus.ready);
      expect(process.permission.requests, 0);
      // The audio session controller configured the session.
      expect(process.session.configurations, isNotEmpty);

      // A headset play key reaches the attached handler.
      await process.handler.play();
      await pumpEventQueue();
      expect(process.engine.state.status, PlaybackStatus.playing);
      // The first play of the restored book asks once (Android 13, never
      // asked before).
      expect(process.permission.requests, 1);

      // A call pauses it (the controller listens to the session).
      process.session.beginInterruption(InterruptionKind.pause);
      await pumpEventQueue();
      expect(process.engine.state.status, PlaybackStatus.paused);
    });

    test('without a book to restore the session is left to the first '
        'played book', () async {
      final process = _Process();
      var connected = 0;
      final container = ProviderContainer(
        overrides: [
          playbackEngineProvider.overrideWith((ref) async => process.engine),
          playbackStoreProvider.overrideWith((ref) async => process.store),
          mediaSessionConnectorProvider.overrideWithValue((engine) async {
            connected++;
            return null;
          }),
        ],
      );
      addTearDown(container.dispose);
      expect(
        await container.read(playbackRestoreProvider.future),
        RestoreOutcome.noLastBook,
      );
      expect(connected, 0);
    });
  });

  group('a fresh handler', () {
    test('keeps presses until the engine is attached, then runs them through '
        'the button policy', () async {
      final process = _Process();
      await process.handler.play();
      await process.handler.play();
      var opened = 0;
      await process.handler.attach(process.engine);
      process.handler.openLastPlayed = () async => opened++;
      await process.handler.deliverPending();
      expect(opened, 2, reason: 'no book loaded: each play opens the last');
      await process.handler.deliverPending();
      expect(opened, 2, reason: 'delivered once');
      await process.handler.detach();
      await process.engine.dispose();
    });

    test('keeps at most a few presses', () async {
      final process = _Process();
      for (var i = 0; i < 10; i++) {
        await process.handler.play();
      }
      var opened = 0;
      await process.handler.attach(process.engine);
      process.handler.openLastPlayed = () async => opened++;
      await process.handler.deliverPending();
      expect(opened, GolpoAudioHandler.maxPendingPresses);
      await process.handler.detach();
      await process.engine.dispose();
    });

    test('ignores presses after it was detached', () async {
      final process = _Process();
      await process.handler.attach(process.engine);
      await process.handler.detach();
      await process.handler.play();
      var opened = 0;
      await process.handler.attach(process.engine);
      process.handler.openLastPlayed = () async => opened++;
      await process.handler.deliverPending();
      expect(opened, 0);
      await process.handler.detach();
      await process.engine.dispose();
    });
  });

  group('restore on open', () {
    testWidgets('a failing store read leaves the app usable', (tester) async {
      await seedLastPlayedBook();
      await pumpGolpoApp(
        tester,
        overrides: [
          playbackStoreProvider.overrideWith(
            (ref) async => _LastPlayedFails(
              ProgressPlaybackStore(
                await ref.watch(progressStoreProvider.future),
              ),
            ),
          ),
        ],
      );
      expect(await openAppAndAwaitRestore(tester), RestoreOutcome.storeFailed);
      expect(find.byKey(miniPlayerKey), findsNothing);
      expect(testPlayer.backend.calls, isEmpty);

      // The book is also on the continue-listening card; tap its row.
      await tester.tap(bookRowFinder('Dune'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.byKey(miniPlayerKey), findsOneWidget);
      expect(testPlayer.backend.status.isSounding, isTrue);
    });

    testWidgets('an engine that cannot be created leaves the library usable', (
      tester,
    ) async {
      await seedLastPlayedBook();
      await pumpGolpoApp(
        tester,
        overrides: [
          playbackEngineProvider.overrideWith(
            (ref) async => throw StateError('no audio'),
          ),
        ],
      );
      expect(await openAppAndAwaitRestore(tester), RestoreOutcome.storeFailed);
      expect(find.byKey(miniPlayerKey), findsNothing);
      expect(screenHeading('Library'), findsOneWidget);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(find.byKey(libraryEmptyStateKey), findsNothing);
    });

    testWidgets('the restored book does not play until the user taps play', (
      tester,
    ) async {
      await seedLastPlayedBook();
      expect(await openAppAndAwaitRestore(tester), RestoreOutcome.restored);
      testPlayer.clock.advance(const Duration(minutes: 1));
      await tester.pump(const Duration(milliseconds: 10));
      expect(testPlayer.backend.callsNamed('play'), isEmpty);

      await tester.tap(find.byKey(miniPlayerPlayPauseKey));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(testPlayer.backend.status.isSounding, isTrue);
      expect(byTooltipMessage('Pause'), findsOneWidget);
    });
  });
}
