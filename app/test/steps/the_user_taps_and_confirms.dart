import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: the user taps {'Reset to automatic'} and confirms
Future<void> theUserTapsAndConfirms(WidgetTester tester, String action) async {
  await startReviewScenario(
    tester,
    reviewPort(manual: {1, 2}),
    openScreen: true,
  );
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(chapterMatchesResetConfirmKey));
  await tester.pumpAndSettle();
}
