import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';

/// Usage: playback starts at chapter {7} and the list closes
Future<void> playbackStartsAtChapterAndTheListCloses(
  WidgetTester tester,
  num number,
) async {
  // Twelve equal chapters of an hour: chapter N starts at (N - 1) * 5 minutes.
  expect(
    testPlayer.backend.position,
    Duration(minutes: (number.toInt() - 1) * 5),
  );
  expect(testPlayer.backend.status.isSounding, isTrue);
  expect(find.byKey(chapterListKey), findsNothing);
  expect(find.byKey(playerChapterButtonKey), findsOneWidget);
}
