import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/selection_checks.dart';

/// Usage: the user selects the rows of {'Dune'}, {'Emma'} and {'Ulysses'}
///
/// The first by a long press (which starts selection mode), the others by a
/// tap, which toggles in selection mode.
Future<void> theUserSelectsTheRowsOfAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  await ensureLibraryWithFakeLauncher(tester);
  await longPressRow(tester, param1);
  for (final title in [param2, param3]) {
    await tester.tap(bookRowFinder(title));
    await tester.pumpAndSettle();
  }
}
