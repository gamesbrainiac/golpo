import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row of {'Dracula'} shows the placeholder
Future<void> theRowOfShowsThePlaceholder(
  WidgetTester tester,
  String param1,
) async {
  final row = searchRowFinder(param1);
  expect(row, findsOneWidget);
  expect(
    find.descendant(
      of: row,
      matching: find.byKey(const ValueKey('book-cover-fallback')),
    ),
    findsOneWidget,
  );
  expect(find.descendant(of: row, matching: find.byType(Image)), findsNothing);
}
