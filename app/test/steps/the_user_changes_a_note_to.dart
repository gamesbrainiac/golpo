import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user changes a note to {'Revisit'}
///
/// The book has one manual bookmark with another note; the user opens the
/// sheet, edits it and saves.
Future<void> theUserChangesANoteTo(WidgetTester tester, String param1) async {
  final service = await loadBookWithoutBookmarks(tester);
  final bookmark = await addBookmark(
    tester,
    service,
    const Duration(minutes: 5),
    note: 'Great quote',
  );
  await openBookmarkSheet(tester);
  await editNoteInSheet(tester, bookmark, param1);
}
