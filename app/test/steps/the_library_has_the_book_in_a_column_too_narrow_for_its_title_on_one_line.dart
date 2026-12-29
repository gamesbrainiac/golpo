import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';
import '../support/landscape_harness.dart';
import '../support/library_harness.dart';

/// Usage: the library has the book {'Around the World in Eighty Days'} in a column too narrow for its title on one line
Future<void> theLibraryHasTheBookInAColumnTooNarrowForItsTitleOnOneLine(
  WidgetTester tester,
  String param1,
) async {
  // A tablet in landscape: three columns, each narrower than the title (the
  // test font draws every letter as wide as it is high).
  setWindow(tester, const Size(1280, 800));
  seedBookFiles(await testLibrary.addBook(param1, author: 'Jules Verne'));
}
