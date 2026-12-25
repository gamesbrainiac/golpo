import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/player_harness.dart';

/// Usage: the sheet stays open and playback is not interrupted
Future<void> theSheetStaysOpenAndPlaybackIsNotInterrupted(
  WidgetTester tester,
) async {
  expect(tester.takeException(), isNull);
  expect(find.byType(BookmarkSheet), findsOneWidget);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
