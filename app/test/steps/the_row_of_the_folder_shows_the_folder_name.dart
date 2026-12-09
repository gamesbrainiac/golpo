import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of the folder {'Sci-fi'} shows the folder name
Future<void> theRowOfTheFolderShowsTheFolderName(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(of: folderRowFinder(param1), matching: find.text(param1)),
    findsOneWidget,
  );
}
