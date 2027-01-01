import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';

import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: the user is told so and nothing is sent to the other one
Future<void> theUserIsToldSoAndNothingIsSentToTheOtherOne(
  WidgetTester tester,
) async {
  expect(recapWords(tester, recapMessageKey), contains('could not be reached'));
  await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
  expect(recapWorld.sentTo, hasLength(2));
  for (final sent in recapWorld.sentTo) {
    expect(sent.origin, firstSourceOrigin);
  }
}
