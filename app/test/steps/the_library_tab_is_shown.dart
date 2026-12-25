import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the Library tab is shown
Future<void> theLibraryTabIsShown(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
}
