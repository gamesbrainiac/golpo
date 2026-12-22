import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';

/// Usage: it reads {'Dracula, Project Gutenberg, 1.1 MB, 24 of 24 audio chapters matched'} as one sentence
Future<void> itReadsAsOneSentence(WidgetTester tester, String param1) async {
  expect(cardScenario.focused?.label, param1);
}
