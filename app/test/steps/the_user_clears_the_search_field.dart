import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_search_field.dart';

/// Usage: the user clears the search field
Future<void> theUserClearsTheSearchField(WidgetTester tester) async {
  await tester.tap(find.byKey(librarySearchClearKey));
  await tester.pumpAndSettle();
}
