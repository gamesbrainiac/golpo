import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';

import '../support/fake_chapter_review_port.dart';
import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: the user chooses {'No match'} for the {'Opening credits'} row
Future<void> theUserChoosesForTheRow(
  WidgetTester tester,
  String choice,
  String rowTitle,
) async {
  final port = reviewPort(
    audioTitles: ['Opening credits', ...numberedTitles(23)],
  );
  await startReviewScenario(tester, port, openScreen: true);
  expect(choice, 'No match');
  await chooseForRow(
    tester,
    find.textContaining(rowTitle),
    find.byKey(chapterPickerNoMatchKey),
  );
}
