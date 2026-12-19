import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/bookmark_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a row is focused
///
/// The book has one bookmark, "Great quote" at 12:30 (in the chapter
/// "Opening"); the screen reader focuses its row in the open sheet.
Future<void> aRowIsFocused(WidgetTester tester) async {
  final service = await loadBookWithoutBookmarks(tester);
  final bookmark = await addBookmark(
    tester,
    service,
    const Duration(minutes: 12, seconds: 30),
    note: 'Great quote',
  );
  await openBookmarkSheet(tester);
  playerScenario.focusedNode = nodeOf(tester, bookmarkRowKey(bookmark.id));
}
