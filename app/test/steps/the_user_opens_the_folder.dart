import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/shell_harness.dart';

/// Usage: the user opens the folder {'Sci-fi'}
///
/// Taps the folder's row on the screen that is showing.
Future<void> theUserOpensTheFolder(WidgetTester tester, String param1) async {
  await ensureGolpoApp(tester);
  await tester.tap(folderRowFinder(param1));
  await tester.pumpAndSettle();
}
