import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the book list is on screen
///
/// Starts the app on the Library tab when it is not running yet.
Future<void> theBookListIsOnScreen(WidgetTester tester) async {
  if (!golpoAppPumped) {
    await pumpGolpoApp(tester, overrides: importRig().overridesWithScript);
  }
  expect(find.byType(LibraryScreen), findsOneWidget);
}
