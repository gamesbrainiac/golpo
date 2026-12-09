import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: a book titled {'story'} appears in the library
Future<void> aBookTitledAppearsInTheLibrary(
  WidgetTester tester,
  String title,
) async {
  expect(bookRowFinder(title), findsOneWidget);
}
