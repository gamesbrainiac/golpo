import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has a book {'Dune'} without a cover image
Future<void> theLibraryHasABookWithoutACoverImage(
  WidgetTester tester,
  String param1,
) async {
  await testLibrary.addBook(param1);
}
