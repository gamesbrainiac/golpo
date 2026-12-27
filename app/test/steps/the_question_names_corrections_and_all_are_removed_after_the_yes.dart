import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';

import '../support/auto_scroll_harness.dart';
import '../support/clear_corrections_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: the question names {3} corrections and all are removed after the yes
Future<void> theQuestionNamesCorrectionsAndAllAreRemovedAfterTheYes(
  WidgetTester tester,
  num param1,
) async {
  final f = clearRig;
  expect(
    find.descendant(
      of: find.byKey(companionClearDialogKey),
      matching: find.textContaining('$param1 corrections'),
    ),
    findsOneWidget,
  );
  // Nothing goes before the yes.
  expect(await storedPoints(tester, f, 1), hasLength(1));
  expect(await storedHeardPoints(tester, f, 1), hasLength(2));

  await chooseAction(tester, f, companionClearConfirmKey);
  await settleWithDb(tester, f);

  expect(await storedPoints(tester, f, 1), isEmpty);
  expect(await storedHeardPoints(tester, f, 1), isEmpty);
  // The marker is back where the plain proportion puts it.
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
}
