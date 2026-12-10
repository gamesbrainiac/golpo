import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/now_playing_bar.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'shell_harness.dart';

/// What a player-ui scenario has said about its book so far.
class PlayerScenario {
  String title = 'Dune';
  String author = 'Frank Herbert';
  bool withChapters = true;
  Duration? skipBack;
  Duration? skipForward;

  /// Whether the book is seeded, loaded and playing.
  bool loaded = false;

  /// The held scrubber drag (finger down, not released), if any.
  TestGesture? scrubDrag;

  /// The (elapsed, chapter remaining, book left) texts seen while audio
  /// advanced, one entry per second.
  final List<(String, String, String)> timesSeen = [];
}

PlayerScenario? _scenario;

/// The scenario state of the running test, created on first use.
PlayerScenario get playerScenario {
  if (_scenario == null) {
    _scenario = PlayerScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// Lets the engine's queued work and the drift queries behind it finish.
Future<void> settlePlayer(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Seeds the scenario's book, starts the app, taps the book in the Library
/// (which loads and plays it) and applies the skip intervals. Does nothing
/// when that has happened already.
Future<void> ensureBookLoaded(WidgetTester tester) async {
  final scenario = playerScenario;
  if (scenario.loaded) return;
  scenario.loaded = true;
  await testLibrary.repository.createBook(
    NewBook(
      title: scenario.title,
      author: scenario.author,
      files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
      chapters: scenario.withChapters
          ? const [
              NewBookChapter(title: 'Opening', startMs: 0, endMs: 1800000),
              NewBookChapter(
                title: 'The Desert Planet',
                startMs: 1800000,
                endMs: 3600000,
              ),
            ]
          : const [],
    ),
  );
  await ensureGolpoApp(tester);
  await tester.tap(find.text(scenario.title));
  await settlePlayer(tester);
  final engine = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(playbackEngineProvider).requireValue;
  final back = scenario.skipBack;
  final forward = scenario.skipForward;
  if (back != null) await engine.setSkipBackInterval(back);
  if (forward != null) await engine.setSkipForwardInterval(forward);
  await settlePlayer(tester);
}

/// Opens the full-screen player by tapping the now-playing bar, unless it is
/// open already.
Future<void> ensurePlayerOpen(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  if (find.byKey(playerCoverKey).evaluate().isNotEmpty) return;
  await tester.tap(
    find.descendant(
      of: find.byKey(nowPlayingBarKey),
      matching: find.text(playerScenario.title),
    ),
  );
  await tester.pumpAndSettle();
}
