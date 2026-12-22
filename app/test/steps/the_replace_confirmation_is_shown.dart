import 'package:flutter_test/flutter_test.dart';

import '../support/choose_audiobook_harness.dart';

/// Usage: the replace confirmation is shown
Future<void> theReplaceConfirmationIsShown(WidgetTester tester) async {
  expect(chooseScenario.confirm.asked, isNotEmpty);
}
