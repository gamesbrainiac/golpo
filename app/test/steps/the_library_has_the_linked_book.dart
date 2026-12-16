import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has the linked book {'Dune'}
Future<void> theLibraryHasTheLinkedBook(
  WidgetTester tester,
  String param1,
) async {
  await testLibrary.addLinkedBook(param1);
}
