import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/recap/recap_text.dart';

import '../support/recap_harness.dart';

/// Usage: the listener taps {'Open AI summaries'} in the Recap tab
Future<void> theListenerTapsInTheRecapTab(
  WidgetTester tester,
  String param1,
) async {
  // An answer that read too little of the text leads to the settings.
  recapWorld.readTokens = 10;
  await openRecapPlayer(tester);
  await openRecapTab(tester);
  await tapRecap(tester, recapChapterKey(1));
  final link = recapStepKey(RecapStep.aiSettings);
  expect(
    find.descendant(of: find.byKey(link), matching: find.text(param1)),
    findsOneWidget,
  );
  await tapRecap(tester, link);
  await tester.pumpAndSettle();
}
