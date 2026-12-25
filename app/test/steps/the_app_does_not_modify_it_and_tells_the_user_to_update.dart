import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/recovery/library_open_problem.dart';

import '../support/library_checks.dart';

/// Usage: the app does not modify it and tells the user to update
Future<void> theAppDoesNotModifyItAndTellsTheUserToUpdate(
  WidgetTester tester,
) async {
  expect(find.byKey(libraryNewerVersionKey), findsOneWidget);
  expect(find.text(libraryNewerVersionTitle), findsOneWidget);
  expect(find.text(libraryNewerVersionMessage), findsOneWidget);
  expect(find.text(libraryNewerVersionPromise), findsOneWidget);
  expectNoLibraryMutations();
}
