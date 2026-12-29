import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the user starts selection mode with {'Anna'}
Future<void> theUserStartsSelectionModeWith(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await tester.longPress(bookRowFinder(param1));
  await tester.pumpAndSettle();
}
