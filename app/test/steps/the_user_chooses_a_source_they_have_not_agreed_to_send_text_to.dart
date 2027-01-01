import 'package:flutter_test/flutter_test.dart';

import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: the user chooses a source they have not agreed to send text to
Future<void> theUserChoosesASourceTheyHaveNotAgreedToSendTextTo(
  WidgetTester tester,
) async {
  await openPlayerWithTwoSources(tester, otherHasConsent: false);
  await chooseSourceInSettings(tester, 'other');
  expect(recapWorld.sentTo, isEmpty);
}
