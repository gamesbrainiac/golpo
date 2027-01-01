import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';

import '../support/ai_sources_world.dart';
import '../support/recap_harness.dart';

/// Usage: Golpo asks before any text is sent to it
Future<void> golpoAsksBeforeAnyTextIsSentToIt(WidgetTester tester) async {
  await openRecapTab(tester);
  await tapRecap(tester, recapChapterKey(0));
  expect(find.byKey(aiConsentSheetKey), findsOneWidget);
  expect(find.text(otherSourceOrigin), findsOneWidget);
  expect(recapWorld.sentTo, isEmpty);
  // After a no nothing goes out, not even to the source agreed to before.
  await tapRecap(tester, aiConsentNoKey);
  expect(recapWorld.sentTo, isEmpty);
  await tapRecap(tester, recapStepKey(RecapStep.tryAgain));
  await tapRecap(tester, aiConsentYesKey);
  expect(recapWorld.sentTo.first.origin, otherSourceOrigin);
}
