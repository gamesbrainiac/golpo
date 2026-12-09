import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the Library list is at the same scroll position
Future<void> theLibraryListIsAtTheSameScrollPosition(
  WidgetTester tester,
) async {
  expect(recordedLibraryOffset, isNotNull);
  expect(libraryScrollOffset(tester), recordedLibraryOffset);
}
