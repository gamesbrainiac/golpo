import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/search_harness.dart';

/// Usage: the library holds {'Dracula'} and the Search tab is open with {'Mock Store'}
Future<void> theLibraryHoldsAndTheSearchTabIsOpenWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await testLibrary.addBook(param1);
  addSearchPlugin(param2);
  await openSearchTab(tester);
}
