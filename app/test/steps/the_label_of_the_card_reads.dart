import 'package:flutter_test/flutter_test.dart';

import '../support/text_symbol_harness.dart';

/// Usage: the label of the card reads {'Dracula, Bram Stoker, local, has a text, not started'}
Future<void> theLabelOfTheCardReads(WidgetTester tester, String param1) async {
  expect(focusedCardLabel, param1);
}
