import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the text of {'Dune'} is unlinked
Future<void> theTextOfIsUnlinked(WidgetTester tester, String param1) async {
  await tester.runAsync(() => unlinkTextOf(testLibrary.bookIds[param1]!));
  await tester.pumpAndSettle();
}
