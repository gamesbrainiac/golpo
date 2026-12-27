import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the reason is shown, is gone after a few seconds, and the ear keeps the not found state
Future<void>
theReasonIsShownIsGoneAfterAFewSecondsAndTheEarKeepsTheNotFoundState(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(
    tab.message(tester),
    'The place was not found. Trying again a little later can help.',
  );
  await tab.letMessageGo(tester);
  expect(tab.message(tester), isNull);
  expect(tab.ear(tester).state, EarState.notFound);
}
