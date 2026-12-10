import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';

/// Usage: the user chooses delete for {'Dune'} and dismisses the confirmation
Future<void> theUserChoosesDeleteForAndDismissesTheConfirmation(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryForDelete(tester);
  await chooseDelete(tester, param1);
  await cancelDelete(tester);
}
