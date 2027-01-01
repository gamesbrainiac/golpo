import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the library has a folder {'Sci-fi'} containing {2} books with linked texts
Future<void> theLibraryHasAFolderContainingBooksWithLinkedTexts(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final folder = await testLibrary.addFolder(param1);
  for (var i = 1; i <= param2.round(); i++) {
    final book = await testLibrary.addBook('Book $i', parentId: folder.id);
    await linkTextTo(book.id);
  }
}
