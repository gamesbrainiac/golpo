import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has an empty folder {'Sci-fi'}
Future<void> theLibraryHasAnEmptyFolder(
  WidgetTester tester,
  String param1,
) async {
  await testLibrary.addFolder(param1);
}
