import 'package:flutter_test/flutter_test.dart';

import '../support/unsaved_input_harness.dart';

/// Usage: the listener has typed an address on the AI summaries page, goes back and chooses to leave without saving
Future<void>
theListenerHasTypedAnAddressOnTheAiSummariesPageGoesBackAndChoosesToLeaveWithoutSaving(
  WidgetTester tester,
) async {
  await openTypedAiPage(tester, address: typedAddress);
  await goBackInSystem(tester);
  await answerUnsaved(tester, leave: true);
}
