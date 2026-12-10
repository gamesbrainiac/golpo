import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';
import '../support/relocate_harness.dart';

/// Usage: its entry and progress are deleted
Future<void> itsEntryAndProgressAreDeleted(WidgetTester tester) async {
  final id = testLibrary.bookIds[missingBookTitle]!;
  expect(bookRowFinder(missingBookTitle), findsNothing);
  expect(await testLibrary.repository.getItem(id), isNull);
  expect(await testLibrary.progress.getProgress(id), isNull);
}
