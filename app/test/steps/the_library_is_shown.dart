import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the library is shown
Future<void> theLibraryIsShown(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  await tester.pumpAndSettle();
}
