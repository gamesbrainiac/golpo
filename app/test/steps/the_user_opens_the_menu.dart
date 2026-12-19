import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: the user opens the menu
///
/// Opens the bookmark sheet and its options menu.
Future<void> theUserOpensTheMenu(WidgetTester tester) async {
  await openBookmarkSheet(tester);
  await openBookmarkMenu(tester);
}
