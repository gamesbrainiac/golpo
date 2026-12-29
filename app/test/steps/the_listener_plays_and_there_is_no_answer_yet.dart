import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener plays and there is no answer yet
Future<void> theListenerPlaysAndThereIsNoAnswerYet(WidgetTester tester) async {
  final tab = listeningTab;
  tab.recogniser.answer = null;
  await tab.play(tester);
  expect(tab.recogniser.isRunning, isTrue);
}
