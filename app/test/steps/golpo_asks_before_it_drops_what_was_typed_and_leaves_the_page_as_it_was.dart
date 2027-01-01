import 'package:flutter_test/flutter_test.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: Golpo asks before it drops what was typed, and {'Keep editing'} leaves the page as it was
Future<void> golpoAsksBeforeItDropsWhatWasTypedAndLeavesThePageAsItWas(
  WidgetTester tester,
  String param1,
) async {
  expect(find.text(param1), findsOneWidget);
  await answerUnsaved(tester, leave: false);
  expectTyped(tester, address: typedAddress);
}
