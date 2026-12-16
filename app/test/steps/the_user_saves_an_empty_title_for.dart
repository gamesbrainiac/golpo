import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import '../support/delete_checks.dart';

/// Usage: the user saves an empty title for {'Dune'}
///
/// Opens the row's "Edit details", clears the title and taps Save.
Future<void> theUserSavesAnEmptyTitleFor(
  WidgetTester tester,
  String param1,
) async {
  await ensureLibraryForDelete(tester);
  await tester.tap(find.byTooltip('Actions for $param1'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(rowEditKey));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(editTitleKey), '');
  await tester.tap(find.byKey(editSaveKey));
  await tester.pumpAndSettle();
}
