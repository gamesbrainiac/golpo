import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the estimate is as it was before and the ear is grey
Future<void> theEstimateIsAsItWasBeforeAndTheEarIsGrey(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.markerAt, tab.follow.markedBlock);
  expect(await tab.heard(tester, 1), isEmpty);
  expect(tab.ear(tester).state, EarState.none);
}
