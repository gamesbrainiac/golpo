import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/shell_harness.dart';

/// Usage: the Library tab still lists the book {'Dune'}
Future<void> theLibraryTabStillListsTheBook(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(destinationLabel('Library'));
  await tester.pumpAndSettle();
  expect(bookRowFinder(param1), findsOneWidget);
}
