import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener has pressed play and there is no answer yet
Future<void> theListenerHasPressedPlayAndThereIsNoAnswerYet(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  await tab.pauseUnheard(tester);
  tab.recogniser.answer = null;
  await tab.play(tester);
  expect(tab.recogniser.isRunning, isTrue);
}
