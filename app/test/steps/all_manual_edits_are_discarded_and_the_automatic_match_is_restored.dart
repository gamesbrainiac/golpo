import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';

import '../support/match_review_scenario.dart';

/// Usage: all manual edits are discarded and the automatic match is restored
Future<void> allManualEditsAreDiscardedAndTheAutomaticMatchIsRestored(
  WidgetTester tester,
) async {
  expect(reviewRig.port.calls, contains('reset'));
  expect(reviewRig.port.rows.where((r) => r.manual), isEmpty);
  expect(find.text(ChapterReviewText.changedByYou), findsNothing);
}
