import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener chooses {'Find my place'} and there is no answer yet
Future<void> theListenerChoosesAndThereIsNoAnswerYet(
  WidgetTester tester,
  String param1,
) async {
  final tab = listeningTabOrNull ?? await openListeningTab(tester);
  tab.recogniser.answer = null;
  await tab.tapText(tester, param1);
  expect(tab.ear(tester).state, EarState.working);
}
