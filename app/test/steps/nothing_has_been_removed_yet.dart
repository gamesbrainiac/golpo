import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/test_file_system.dart';

/// Usage: nothing has been removed yet
Future<void> nothingHasBeenRemovedYet(WidgetTester tester) async {
  expect(testFileSystem.deleted, isEmpty);
  expect(anyLibraryRow, findsWidgets);
}
