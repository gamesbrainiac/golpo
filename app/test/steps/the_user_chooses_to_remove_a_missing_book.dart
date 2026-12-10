import 'package:flutter_test/flutter_test.dart';

import '../support/relocate_harness.dart';

/// Usage: the user chooses to remove a missing book
///
/// Chooses "Remove from library" in the row's actions and confirms the
/// delete confirmation that follows.
Future<void> theUserChoosesToRemoveAMissingBook(WidgetTester tester) async {
  await ensureMissingBookLibrary(tester);
  await chooseRemove(tester, missingBookTitle);
  await confirmRemoval(tester);
}
