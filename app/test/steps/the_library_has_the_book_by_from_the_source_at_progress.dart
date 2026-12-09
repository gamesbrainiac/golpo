import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has the book {'Dune'} by {'Frank Herbert'} from the source {'local'} at {42}% progress
Future<void> theLibraryHasTheBookByFromTheSourceAtProgress(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  num param4,
) async {
  await testLibrary.addBook(
    param1,
    author: param2,
    sourceId: param3,
    percent: param4.round(),
  );
}
