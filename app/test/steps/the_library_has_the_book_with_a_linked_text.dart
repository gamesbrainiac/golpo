import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';
import '../support/library_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the library has the book {'Dracula'} with a linked text
Future<void> theLibraryHasTheBookWithALinkedText(
  WidgetTester tester,
  String param1,
) async {
  final book = await testLibrary.addBook(param1);
  seedBookFiles(book);
  await linkTextTo(book.id);
}
