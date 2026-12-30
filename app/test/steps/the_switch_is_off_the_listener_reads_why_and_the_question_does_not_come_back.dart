import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is off, the listener reads why, and the question does not come back
Future<void> theSwitchIsOffTheListenerReadsWhyAndTheQuestionDoesNotComeBack(
  WidgetTester tester,
) async {
  expect(
    listeningTab.message(tester),
    listeningProblemText(ListeningProblem.permissionRefused),
  );
  await expectOffAndNeverAskedAgain(tester);
  expect(listeningTab.recogniser.prepared, hasLength(1));
}
