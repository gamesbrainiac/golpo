import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of the folder {'Sci-fi'} shows the item count {4}
Future<void> theRowOfTheFolderShowsTheItemCount(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  expect(
    find.descendant(
      of: folderRowFinder(param1),
      matching: find.textContaining('${param2.round()} books'),
    ),
    findsOneWidget,
  );
}
