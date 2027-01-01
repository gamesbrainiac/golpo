import 'package:flutter_test/flutter_test.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: no question is shown and both are still there
Future<void> noQuestionIsShownAndBothAreStillThere(WidgetTester tester) async {
  expect(unsavedQuestion, findsNothing);
  expectTyped(tester, address: typedAddress, token: typedToken);
}
