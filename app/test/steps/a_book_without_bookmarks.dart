import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: a book without bookmarks
///
/// A loaded book whose automatic play bookmark has been removed.
Future<void> aBookWithoutBookmarks(WidgetTester tester) async {
  await loadBookWithoutBookmarks(tester);
  expect(await storedBookmarks(tester), isEmpty);
}
