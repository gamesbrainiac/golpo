import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row of {'Dracula'} shows no narrator and no duration
Future<void> theRowOfShowsNoNarratorAndNoDuration(
  WidgetTester tester,
  String param1,
) async {
  final row = searchRowFinder(param1);
  expect(row, findsOneWidget);
  expect(
    find.descendant(of: row, matching: find.textContaining('Narrated by')),
    findsNothing,
  );
  expect(
    find.descendant(
      of: row,
      matching: find.textContaining(RegExp(r'^\d+ (h|min)')),
    ),
    findsNothing,
  );
}
