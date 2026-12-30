import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/recap_harness.dart';

/// Usage: that summary is still shown and says that there is more since then
Future<void> thatSummaryIsStillShownAndSaysThatThereIsMoreSinceThen(
  WidgetTester tester,
) async {
  expect(find.textContaining('Jim Hawkins finds'), findsOneWidget);
  expect(
    recapWords(tester, recapLabelKey),
    allOf(contains(recapChapterTitles[2]), contains('heard more since then')),
  );
}
