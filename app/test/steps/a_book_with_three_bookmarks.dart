import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: a book with three bookmarks
///
/// Two manual bookmarks (one with a note) and one automatic one.
Future<void> aBookWithThreeBookmarks(WidgetTester tester) async {
  await ensureBookmarkApp(tester);
  final service = await loadBookWithoutBookmarks(tester);
  await addBookmark(
    tester,
    service,
    const Duration(minutes: 5),
    note: 'Great quote',
  );
  await addBookmark(tester, service, const Duration(minutes: 35));
  await addBookmark(tester, service, const Duration(minutes: 40), auto: true);
  expect(await storedBookmarks(tester), hasLength(3));
}
