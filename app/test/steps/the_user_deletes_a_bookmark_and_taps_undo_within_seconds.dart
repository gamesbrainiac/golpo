import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user deletes a bookmark and taps undo within {5} seconds
///
/// The row is gone at once; four seconds later (the fake clock moves, nothing
/// waits) the undo control is still offered and the user taps it.
Future<void> theUserDeletesABookmarkAndTapsUndoWithinSeconds(
  WidgetTester tester,
  num param1,
) async {
  final service = await loadBookWithoutBookmarks(tester);
  final bookmark = await addBookmark(
    tester,
    service,
    const Duration(minutes: 5),
    note: 'Great quote',
  );
  deletedBookmark = bookmark;
  await openBookmarkSheet(tester);
  await deleteInSheet(tester, bookmark);
  expect(find.byKey(bookmarkRowKey(bookmark.id)), findsNothing);
  await tester.pump(Duration(seconds: param1.toInt() - 1));
  await tester.tap(find.byKey(bookmarkUndoKey));
  await tester.pumpAndSettle();
}
