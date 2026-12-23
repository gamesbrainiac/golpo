import 'package:flutter_test/flutter_test.dart';

import '../support/remove_downloads_harness.dart';

/// Usage: the user opens the remove confirmation of {'Mock Store'}
Future<void> theUserOpensTheRemoveConfirmationOf(
  WidgetTester tester,
  String param1,
) async {
  await openRemoveConfirmation(tester, param1);
}
