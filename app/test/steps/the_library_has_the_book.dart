import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';
import '../support/library_harness.dart';

/// Usage: the library has the book {'Dune'}
Future<void> theLibraryHasTheBook(WidgetTester tester, String param1) async {
  seedBookFiles(await testLibrary.addBook(param1));
}
