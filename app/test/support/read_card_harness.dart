// The Companion text card's Read action over the real player (task 2.15): the
// book detail screen with the card's fake port, the fake reader, and the real
// engine over the test backend.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/book_detail/library_book_harness.dart';
import 'companion_card_harness.dart';
import 'library_harness.dart';
import 'player_text_harness.dart';
import 'player_ui_harness.dart' show appContainer, settlePlayer;
import 'shell_harness.dart';

/// What the Read scenarios said about the player before the screen opens.
class ReadScenario {
  /// The book that is playing when the screen opens, if any.
  LibraryBook? playing;
}

ReadScenario? _read;

ReadScenario get readScenario {
  if (_read == null) {
    addTearDown(() => _read = null);
  }
  return _read ??= ReadScenario();
}

/// Seeds [title] as a book that will be playing when the screen opens.
Future<void> seedPlayingBook(String title) async {
  readScenario.playing = await testLibrary.repository.createBook(
    NewBook(
      title: title,
      files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
    ),
  );
}

/// Opens the card's book detail screen once (the "When" of the Read
/// scenarios), over the fake reader; loads and plays the seeded playing book.
Future<void> ensureReadScreen(WidgetTester tester) async {
  if (golpoAppPumped) return;
  await openLibraryBook(
    tester,
    cardScenario.book!,
    overrides: playerTextOverrides(port: cardScenario.port),
  );
  final playing = readScenario.playing;
  if (playing == null) return;
  // Like the player scenarios: the engine runs on the fake clock, so its
  // work is pumped, never awaited in real time.
  unawaited(appContainer(tester).read(playbackEngineProvider.future));
  await settlePlayer(tester);
  final engine = readEngine(tester);
  unawaited(engine.load(playing.id));
  await settlePlayer(tester);
  unawaited(engine.play());
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}

PlaybackEngine readEngine(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider).requireValue;
