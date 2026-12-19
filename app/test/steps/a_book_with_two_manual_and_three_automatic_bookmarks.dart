import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: a book with two manual and three automatic bookmarks
///
/// The bookmark that starting playback made is removed first, so the book
/// has exactly these five: manual at 5:00 ("Great quote") and 35:00, and
/// automatic at 10:00, 20:00 and 40:00.
Future<void> aBookWithTwoManualAndThreeAutomaticBookmarks(
  WidgetTester tester,
) async {
  final service = await loadBookWithoutBookmarks(tester);
  await addBookmark(
    tester,
    service,
    const Duration(minutes: 5),
    note: 'Great quote',
  );
  await addBookmark(tester, service, const Duration(minutes: 35));
  for (final minutes in [10, 20, 40]) {
    await addBookmark(tester, service, Duration(minutes: minutes), auto: true);
  }
}
