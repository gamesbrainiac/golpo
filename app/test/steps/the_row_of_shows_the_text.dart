import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Dune'} shows the text {'42%'}
Future<void> theRowOfShowsTheText(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(bookRowFinder(param1), findsOneWidget);
  expect(
    find.descendant(
      of: bookRowFinder(param1),
      matching: find.textContaining(param2),
    ),
    findsAtLeastNWidgets(1),
  );
}
