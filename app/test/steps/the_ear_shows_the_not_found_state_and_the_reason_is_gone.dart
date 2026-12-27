import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the ear shows the not found state and the reason is gone
Future<void> theEarShowsTheNotFoundStateAndTheReasonIsGone(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  tab.narrator = (_, _) => null;
  await tab.tap(tester, findMyPlaceKey);
  await tab.letMessageGo(tester);
  expect(tab.ear(tester).state, EarState.notFound);
  expect(tab.message(tester), isNull);
}
