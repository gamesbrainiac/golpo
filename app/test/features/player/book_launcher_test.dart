import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

/// A media session on a recording port, started by the connector like the
/// app's audio_service handler (which the host has none of).
final class _Session {
  final port = FakeMediaSessionPort();
  MediaSessionController? controller;
  int connects = 0;

  Override get override =>
      mediaSessionConnectorProvider.overrideWithValue((engine) async {
        connects++;
        controller = MediaSessionController(
          engine: engine,
          port: port,
          clock: testPlayer.clock,
          options: const MediaSessionOptions(
            platform: MediaSessionPlatform.android,
          ),
        )..start();
        return null;
      });

  Future<void> dispose() async => controller?.dispose();
}

ProviderContainer _container([List<Override> overrides = const []]) {
  final container = ProviderContainer(
    overrides: [...libraryOverrides(), ...overrides],
  );
  addTearDown(container.dispose);
  return container;
}

int _loads() => testPlayer.backend.callsNamed('load').length;

void main() {
  group('tap opens', () {
    testWidgets('a row tap plays the book from its saved position and opens '
        'the full-screen player over the mini player', (tester) async {
      final dune = await testLibrary.addBook('Dune', percent: 50);
      await pumpGolpoApp(tester);

      await tester.tap(bookRowFinder('Dune'));
      await settlePlayer(tester);
      await tester.pumpAndSettle();

      final state = appEngine(tester).state;
      expect(state.bookId, dune.id);
      expect(state.status, PlaybackStatus.playing);
      expect(state.position, const Duration(minutes: 30));
      expect(find.byKey(playerCoverKey), findsOneWidget);
      expect(find.byKey(miniPlayerKey, skipOffstage: false), findsOneWidget);
    });

    testWidgets('tapping the loaded book again neither reloads it nor loses '
        'its place', (tester) async {
      await testLibrary.addBook('Dune', percent: 50);
      await pumpGolpoApp(tester);
      await tester.tap(bookRowFinder('Dune'));
      await settlePlayer(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(playerCloseKey));
      await tester.pumpAndSettle();
      final engine = appEngine(tester);
      await engine.seek(const Duration(minutes: 40));
      await engine.pause();
      await settlePlayer(tester);

      await tester.tap(bookRowFinder('Dune'));
      await settlePlayer(tester);
      await tester.pumpAndSettle();

      expect(_loads(), 1);
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.position, const Duration(minutes: 40));
      expect(find.byKey(playerCoverKey), findsOneWidget);
    });

    testWidgets('a double tap opens the player once', (tester) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);

      await tester.tap(bookRowFinder('Dune'));
      await tester.tap(bookRowFinder('Dune'));
      await settlePlayer(tester);
      await tester.pumpAndSettle();

      expect(_loads(), 1);
      expect(find.byType(FullScreenPlayer), findsOneWidget);
      await tester.tap(find.byKey(playerCloseKey));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPlayer), findsNothing);
      expect(find.byKey(miniPlayerKey), findsOneWidget);
    });
  });

  group('resume plays', () {
    test('the loaded book only starts again', () async {
      final dune = await testLibrary.addBook('Dune', percent: 50);
      final container = _container();
      final launcher = container.read(bookLauncherProvider);
      final engine = await container.read(playbackEngineProvider.future);
      await launcher.open(dune.id);
      await engine.pause();

      expect(await launcher.resume(dune.id), BookLaunchResult.opened);
      await pumpEventQueue();

      expect(_loads(), 1);
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.position, const Duration(minutes: 30));
    });

    test('another book is opened at its saved position', () async {
      final dune = await testLibrary.addBook('Dune', percent: 50);
      final emma = await testLibrary.addBook('Emma', percent: 25);
      final container = _container();
      final launcher = container.read(bookLauncherProvider);
      await launcher.open(dune.id);

      expect(await launcher.resume(emma.id), BookLaunchResult.opened);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state.bookId, emma.id);
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.position, const Duration(minutes: 15));
    });
  });

  group('delete unloads', () {
    test('the loaded book stops, the notification goes and the book is '
        'deleted and forgotten', () async {
      final dune = await testLibrary.addBook('Dune', percent: 50);
      final session = _Session();
      addTearDown(session.dispose);
      final container = _container([session.override]);
      await container.read(bookLauncherProvider).open(dune.id);
      await pumpEventQueue();
      expect(session.port.notificationShown, isTrue);
      final availability = await container.read(
        libraryAvailabilityProvider.future,
      );
      await availability.checkBook(dune.id);
      expect(availability.current[dune.id], isNotNull);

      await container.read(deleteBookProvider)(dune.id);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state, PlaybackState.initial);
      expect(testPlayer.backend.status, BackendStatus.idle);
      expect(session.port.notificationShown, isFalse);
      expect(session.port.foreground, isFalse);
      final repository = await container.read(libraryRepositoryProvider.future);
      expect(await repository.getBook(dune.id), isNull);
      expect(availability.current[dune.id], isNull);
    });

    test('deleting another book leaves the playing one alone', () async {
      final dune = await testLibrary.addBook('Dune');
      final emma = await testLibrary.addBook('Emma');
      final container = _container();
      await container.read(bookLauncherProvider).open(dune.id);

      await container.read(deleteBookProvider)(emma.id);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state.bookId, dune.id);
      expect(engine.state.status, PlaybackStatus.playing);
    });

    testWidgets('the mini player goes away', (tester) async {
      await ensureBookLoaded(tester);
      expect(find.byKey(miniPlayerKey), findsOneWidget);

      final deleted = appContainer(tester)
          .read(deleteBookProvider)(appEngine(tester).state.bookId!);
      await settlePlayer(tester);
      await deleted;
      await tester.pumpAndSettle();

      expect(find.byKey(miniPlayerKey), findsNothing);
      expect(appEngine(tester).state, PlaybackState.initial);
    });
  });

  group('results', () {
    test('a book whose files are gone is refused and the playing book goes '
        'on', () async {
      final dune = await testLibrary.addBook('Dune');
      final container = _container();
      final launcher = container.read(bookLauncherProvider);
      await launcher.open(dune.id);
      final emma = await testLibrary.repository.createBook(
        const NewBook(
          title: 'Emma',
          files: [NewBookFile(relativePath: 'gone.mp3', durationMs: 1000)],
        ),
      );
      testPlayer.missingFiles.add('gone.mp3');

      expect(await launcher.open(emma.id), BookLaunchResult.missingFiles);
      expect(await launcher.open('no-such-book'), BookLaunchResult.notFound);

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state.bookId, dune.id);
      expect(engine.state.status, PlaybackStatus.playing);
    });
  });

  group('races', () {
    test('a double open loads once and plays', () async {
      final dune = await testLibrary.addBook('Dune');
      final container = _container();
      final launcher = container.read(bookLauncherProvider);

      await Future.wait([launcher.open(dune.id), launcher.open(dune.id)]);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(_loads(), 1);
      expect(engine.state.bookId, dune.id);
      expect(engine.state.status, PlaybackStatus.playing);
    });

    test('a second book tapped while the first loads ends with the second '
        'playing', () async {
      final dune = await testLibrary.addBook('Dune');
      final emma = await testLibrary.addBook('Emma', percent: 25);
      final container = _container();
      final launcher = container.read(bookLauncherProvider);

      final first = launcher.open(dune.id);
      final second = launcher.open(emma.id);
      await Future.wait([first, second]);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state.bookId, emma.id);
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.position, const Duration(minutes: 15));
      expect(testPlayer.backend.status.isSounding, isTrue);
    });

    test('playBook and the launcher are one path', () async {
      final dune = await testLibrary.addBook('Dune');
      final emma = await testLibrary.addBook('Emma');
      final container = _container();

      final first = container.read(playBookProvider)(dune.id);
      final second = container.read(bookLauncherProvider).open(emma.id);
      await Future.wait([first, second]);
      await pumpEventQueue();

      final engine = await container.read(playbackEngineProvider.future);
      expect(engine.state.bookId, emma.id);
      expect(engine.state.status, PlaybackStatus.playing);
    });
  });

  group('platform effects after open', () {
    test('the audio session, the notification permission policy and the '
        'media session are live', () async {
      final dune = await testLibrary.addBook('Dune');
      final audio = FakeAudioSessionPort();
      final session = _Session();
      addTearDown(session.dispose);
      testPlayer.permission.current = NotificationPermissionStatus.denied;
      final container = _container([
        audioSessionPortProvider.overrideWithValue(audio),
        session.override,
      ]);

      await container.read(bookLauncherProvider).open(dune.id);
      await pumpEventQueue();

      expect(audio.activations, 1);
      expect(
        await container.read(audioSessionControllerProvider.future),
        isNotNull,
      );
      expect(testPlayer.permission.requests, 1);
      expect(session.connects, 1);
      expect(session.port.foreground, isTrue);
      expect(session.port.item!.id, dune.id);

      // Opening again (the loaded book) connects nothing twice.
      await container.read(bookLauncherProvider).open(dune.id);
      expect(session.connects, 1);
    });
  });
}
