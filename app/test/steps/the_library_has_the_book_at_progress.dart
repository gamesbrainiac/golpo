import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has the book {'Fresh'} at {0}% progress
Future<void> theLibraryHasTheBookAtProgress(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  await testLibrary.addBook(param1, percent: param2.round());
}
