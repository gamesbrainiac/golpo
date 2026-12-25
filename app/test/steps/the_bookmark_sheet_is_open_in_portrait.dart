import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/bookmark_harness.dart';
import '../support/device_fixtures.dart';
import '../support/player_ui_harness.dart';

/// Usage: the bookmark sheet is open in portrait
Future<void> theBookmarkSheetIsOpenInPortrait(WidgetTester tester) async {
  useDevice(tester, phone);
  await openBookmarkSheet(tester);
  expect(find.byType(BookmarkSheet), findsOneWidget);
  expect(appEngine(tester).state.isPlaying, isTrue);
}
