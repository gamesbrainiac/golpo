import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';

/// Usage: nothing is copied
Future<void> nothingIsCopied(WidgetTester tester) async {
  expect(cardScenario.picker.opened, 1);
  expect(cardScenario.gateway.runs, isEmpty);
}
