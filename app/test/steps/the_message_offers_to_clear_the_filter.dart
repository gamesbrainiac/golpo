import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';

/// Usage: the message offers to clear the filter
Future<void> theMessageOffersToClearTheFilter(WidgetTester tester) async {
  expect(find.text('Clear filter'), findsOneWidget);
  await tester.tap(find.text('Clear filter'));
  await tester.pumpAndSettle();
  expect(find.byKey(libraryFilterNoMatchesKey), findsNothing);
  expect(find.text('Fresh'), findsWidgets);
}
