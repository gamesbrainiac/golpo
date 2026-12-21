import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library contains the book {'Dracula'}
Future<void> theLibraryContainsTheBook(
  WidgetTester tester,
  String param1,
) async {
  await testLibrary.addBook(param1);
  await tester.pumpAndSettle();
}
