import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: the source in use cannot be reached and another one is saved
Future<void> theSourceInUseCannotBeReachedAndAnotherOneIsSaved(
  WidgetTester tester,
) async {
  await openPlayerWithTwoSources(tester);
  recapWorld.down.add(firstSourceOrigin);
  await openRecapTab(tester);
  await tapRecap(tester, recapChapterKey(0));
}
