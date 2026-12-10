import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: all listed elements are visible with the current book data
///
/// The scrubber and its times belong to the scrubber task (PLY-303) and are
/// not checked here.
Future<void> allListedElementsAreVisibleWithTheCurrentBookData(
  WidgetTester tester,
) async {
  final scenario = playerScenario;
  expect(tester.takeException(), isNull, reason: 'layout overflow');
  expect(find.byKey(playerCoverKey), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(playerTitleKey)).data, scenario.title);
  expect(
    tester.widget<Text>(find.byKey(playerAuthorKey)).data,
    scenario.author,
  );
  expect(
    find.descendant(
      of: find.byKey(playerChapterButtonKey),
      matching: find.text('Opening'),
    ),
    findsOneWidget,
  );
  final window = tester.view.physicalSize;
  for (final key in [
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
    playerSkipForwardKey,
    playerNextChapterKey,
    playerSpeedKey,
    playerSleepTimerKey,
    playerBookmarksKey,
    playerOutputKey,
  ]) {
    expect(find.byKey(key), findsOneWidget, reason: '$key');
    final rect = tester.getRect(find.byKey(key));
    expect(rect.width, greaterThanOrEqualTo(44), reason: '$key');
    expect(rect.height, greaterThanOrEqualTo(44), reason: '$key');
    expect(rect.left, greaterThanOrEqualTo(0), reason: '$key');
    expect(rect.right, lessThanOrEqualTo(window.width), reason: '$key');
    expect(rect.bottom, lessThanOrEqualTo(window.height), reason: '$key');
  }
  expect(
    find.descendant(
      of: find.byKey(playerSpeedKey),
      matching: find.text('1.0×'),
    ),
    findsOneWidget,
  );
}
