import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has the books {'Dune'}, {'Emma'} and {'Ulysses'} at {10}% progress
Future<void> theLibraryHasTheBooksAndAtProgress(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  num param4,
) async {
  for (final title in [param1, param2, param3]) {
    await testLibrary.addBook(title, percent: param4.round());
  }
}
