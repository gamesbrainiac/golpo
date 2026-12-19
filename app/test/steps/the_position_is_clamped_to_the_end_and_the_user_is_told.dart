import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_text.dart';

import '../support/player_ui_harness.dart';

/// Usage: the position is clamped to the end and the user is told
///
/// The hour-long book is at 1:00:00 (not at the bookmark's 1:30:00) and a
/// message says so.
Future<void> thePositionIsClampedToTheEndAndTheUserIsTold(
  WidgetTester tester,
) async {
  expect(appEngine(tester).state.position, const Duration(hours: 1));
  expect(find.text(bookmarkBeyondEndNotice), findsOneWidget);
}
