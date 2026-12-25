import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback and all player controls work
Future<void> playbackAndAllPlayerControlsWork(WidgetTester tester) async {
  final backend = testPlayer.backend;
  testPlayer.clock.advance(const Duration(seconds: 30));
  await settlePlayer(tester);
  expect(backend.status.isSounding, isTrue, reason: 'it plays offline');
  await tester.tap(find.byKey(playerPlayPauseKey));
  await settlePlayer(tester);
  expect(backend.status.playing, isFalse);
  await tester.tap(find.byKey(playerPlayPauseKey));
  await settlePlayer(tester);
  expect(backend.status.isSounding, isTrue);
  final before = backend.position;
  await tester.tap(find.byKey(playerSkipForwardKey));
  await settlePlayer(tester);
  expect(backend.position, greaterThan(before));
  await tester.tap(find.byKey(playerNextChapterKey));
  await settlePlayer(tester);
  // Every sheet opens and closes with no error, spinner or network wording.
  for (final key in <Key>[
    playerChapterButtonKey,
    playerSpeedKey,
    playerSleepTimerKey,
    playerBookmarksKey,
    playerQueueKey,
    playerOutputKey,
  ]) {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget, reason: '$key opens');
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.textContaining(
        RegExp('offline|network|internet', caseSensitive: false),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }
}
