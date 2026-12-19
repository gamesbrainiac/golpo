import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user taps export
///
/// Opens the bookmark sheet and its options menu, then taps Export bookmarks.
Future<void> theUserTapsExport(WidgetTester tester) async {
  await openBookmarkSheet(tester);
  await openBookmarkMenu(tester);
  await tester.tap(find.byKey(bookmarkExportKey));
  await tester.pumpAndSettle();
}
