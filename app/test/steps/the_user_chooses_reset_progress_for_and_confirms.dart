import 'package:flutter_test/flutter_test.dart';

import '../support/progress_checks.dart';

/// Usage: the user chooses reset progress for {'Dune'} and confirms
Future<void> theUserChoosesResetProgressForAndConfirms(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryForProgress(tester);
  await chooseResetProgress(tester, param1);
  await tester.tap(find.byKey(resetConfirmKey));
  await tester.pumpAndSettle();
}
