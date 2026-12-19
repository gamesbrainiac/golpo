import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: a bookmark beyond the current book duration after a file change
///
/// The book lasts an hour; its only bookmark, "Old place", is at 1:30:00.
Future<void> aBookmarkBeyondTheCurrentBookDurationAfterAFileChange(
  WidgetTester tester,
) async {
  final service = await loadBookWithoutBookmarks(tester);
  bookmarkToTap = await addBookmark(
    tester,
    service,
    const Duration(hours: 1, minutes: 30),
    note: 'Old place',
  );
}
