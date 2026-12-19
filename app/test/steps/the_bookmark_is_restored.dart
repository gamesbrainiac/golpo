import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/bookmark_harness.dart';

/// Usage: the bookmark is restored
///
/// The same bookmark (id, position, note, kind and created time) is stored
/// again and its row is back.
Future<void> theBookmarkIsRestored(WidgetTester tester) async {
  final before = deletedBookmark!;
  final stored = await storedBookmarks(tester);
  expect(stored, [before]);
  expect(find.byKey(bookmarkRowKey(before.id)), findsOneWidget);
  expect(find.byKey(bookmarkUndoBarKey), findsNothing);
}
