import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart' show byTooltipMessage;
import '../support/restore_harness.dart';

/// Usage: the mini player shows the last book at its saved position, paused
Future<void> theMiniPlayerShowsTheLastBookAtItsSavedPositionPaused(
  WidgetTester tester,
) async {
  final scenario = restoreScenario;
  final bar = find.byKey(miniPlayerKey);
  expect(bar, findsOneWidget);
  expect(find.descendant(of: bar, matching: find.text('Dune')), findsWidgets);
  // Paused: the button offers Play, and nothing sounds.
  expect(byTooltipMessage('Play'), findsOneWidget);
  expect(byTooltipMessage('Pause'), findsNothing);
  expect(testPlayer.backend.status.playing, isFalse);
  expect(testPlayer.backend.callsNamed('play'), isEmpty);
  final state = appEngine(tester).state;
  expect(state.bookId, scenario.bookId);
  expect(state.status, PlaybackStatus.ready);
  expect(state.position, scenario.position);
  expect(state.speed, scenario.speed);
  final progress = tester
      .widget<LinearProgressIndicator>(find.byKey(miniPlayerProgressKey))
      .value!;
  expect(progress, closeTo(scenario.position.inMilliseconds / 3600000, 1e-6));
  // Restoring wrote nothing: the saved position is where the kill left it.
  final saved = await testLibrary.progress.getProgress(scenario.bookId!);
  expect(saved!.positionMs, scenario.position.inMilliseconds);
}
