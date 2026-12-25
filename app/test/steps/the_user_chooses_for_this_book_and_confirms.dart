import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';

import '../support/clear_corrections_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: the user chooses {'Clear corrections'} for this book and confirms
///
/// The book has correction points in two chapters; the action is the one for
/// the whole book on a paragraph's sheet, and the confirmation is accepted.
Future<void> theUserChoosesForThisBookAndConfirms(
  WidgetTester tester,
  String action,
) async {
  expect(action, 'Clear corrections');
  final f = await openClearScenario(tester);
  await tapParagraph(tester, f, 1, 5);
  await chooseAction(tester, f, readerClearBookKey);
  await chooseAction(tester, f, companionClearConfirmKey);
  await settleWithDb(tester, f);
}
