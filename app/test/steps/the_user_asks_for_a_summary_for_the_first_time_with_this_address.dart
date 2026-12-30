import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/ai_server_harness.dart';

/// Usage: the user asks for a summary for the first time with this address
///
/// The Recap tab does not exist yet (SUM-305), so this does what its button
/// will do: it asks for the model and sends it a text as soon as it has one.
Future<void> theUserAsksForASummaryForTheFirstTimeWithThisAddress(
  WidgetTester tester,
) async {
  final lab = await aiServerLab(tester)
    ..answer = chatAnswer('A summary.');
  await seedAiServer(lab.store, consent: false);
  await openAiServerScreen(tester, lab);
  await askForASummary(tester);
}

/// Asks as the button of a summary will.
Future<void> askForASummary(WidgetTester tester) async {
  final context = tester.element(find.byType(AiServerScreen));
  Future<void> summarise() async {
    final model = await summaryModelAfterConsent(context);
    try {
      await model?.answer(instruction: 'Summarise.', text: 'Chapter 1.');
    } on AiServerException {
      // The test ended while the answer was on its way.
    }
  }

  unawaited(summarise());
  await tester.pumpAndSettle();
}
