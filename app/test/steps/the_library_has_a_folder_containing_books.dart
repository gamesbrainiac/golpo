import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has a folder {'Sci-fi'} containing {4} books
Future<void> theLibraryHasAFolderContainingBooks(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final folder = await testLibrary.addFolder(param1);
  await testLibrary.addBooks(param2.round(), parentId: folder.id);
}
