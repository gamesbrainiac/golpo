import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: two sources are saved and the user chooses the other one
Future<void> twoSourcesAreSavedAndTheUserChoosesTheOtherOne(
  WidgetTester tester,
) async {
  await openPlayerWithTwoSources(tester);
  await openRecapTab(tester);
  await tapRecap(tester, recapChapterKey(0));
  expect(recapWorld.sentTo.map((sent) => sent.origin).toSet(), {
    firstSourceOrigin,
  });
  recapWorld.sentTo.clear();
  await tapRecap(tester, recapBackKey);
  await chooseSourceInSettings(tester, 'other');
}
