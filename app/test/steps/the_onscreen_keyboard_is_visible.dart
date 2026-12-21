import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the on-screen keyboard is visible
Future<void> theOnscreenKeyboardIsVisible(WidgetTester tester) async {
  // The scenario names no search: open the tab over a library with enough
  // books to scroll and look for them, as the user would.
  if (!golpoAppPumped) {
    await seedDraculaBooks(8);
    await openSearchTab(tester);
  }
  await tester.tap(find.byKey(searchFieldKey));
  await typeQuery(tester, 'dracula');
  await showKeyboard(tester);
}
