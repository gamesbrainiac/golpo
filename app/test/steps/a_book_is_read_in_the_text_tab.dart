import 'package:flutter_test/flutter_test.dart';

import '../support/hostile_book_harness.dart';

/// Usage: a book is read in the Text tab
Future<void> aBookIsReadInTheTextTab(WidgetTester tester) async {
  await readHostileBookInTextTab(tester);
}
