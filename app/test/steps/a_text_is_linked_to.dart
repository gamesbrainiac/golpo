import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: a text is linked to {'Dune'}
///
/// Writes the link row while the library is on screen.
Future<void> aTextIsLinkedTo(WidgetTester tester, String param1) async {
  await tester.runAsync(() => linkTextTo(testLibrary.bookIds[param1]!));
  await tester.pumpAndSettle();
}
