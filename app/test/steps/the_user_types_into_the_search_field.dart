import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';

import '../support/shell_harness.dart';

/// Usage: the user types {'zzz'} into the search field
Future<void> theUserTypesIntoTheSearchField(
  WidgetTester tester,
  String param1,
) async {
  await ensureGolpoApp(tester);
  if (find.byKey(librarySearchFieldKey).evaluate().isEmpty) {
    await tester.tap(find.byKey(librarySearchButtonKey));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.byKey(librarySearchFieldKey), param1);
  await tester.pumpAndSettle();
}
