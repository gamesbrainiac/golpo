import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the text symbol is not a node of its own
Future<void> theTextSymbolIsNotANodeOfItsOwn(WidgetTester tester) async {
  expectTextSymbolIsDecoration(tester, focusedCardTitle!);
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}
