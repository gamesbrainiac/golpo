import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/unlinked_texts_harness.dart';

/// Usage: the library holds the book {'Dracula'} and an unlinked text {'Dracula'}
Future<void> theLibraryHoldsTheBookAndAnUnlinkedText(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await testLibrary.addBook(param1);
  unlinkedScenario.port.setTexts([unlinkedTextTitled(param2)]);
}
