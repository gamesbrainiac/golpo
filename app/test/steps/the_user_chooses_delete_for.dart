import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';

/// Usage: the user chooses delete for {'Dune'}
Future<void> theUserChoosesDeleteFor(WidgetTester tester, String param1) async {
  await ensureLibraryForDelete(tester);
  await chooseDelete(tester, param1);
}
