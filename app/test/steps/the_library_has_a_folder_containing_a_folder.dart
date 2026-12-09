import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the library has a folder {'Sci-fi'} containing a folder {'Classics'}
Future<void> theLibraryHasAFolderContainingAFolder(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final outer = await testLibrary.addFolder(param1);
  await testLibrary.addFolder(param2, parentId: outer.id);
}
