import 'package:flutter_test/flutter_test.dart';

import '../support/progress_checks.dart';

/// Usage: the user chooses reset progress for {'Dune'} and cancels the confirmation
Future<void> theUserChoosesResetProgressForAndCancelsTheConfirmation(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryForProgress(tester);
  await chooseResetProgress(tester, param1);
  await tester.tap(find.byKey(resetCancelKey));
  await tester.pumpAndSettle();
}
