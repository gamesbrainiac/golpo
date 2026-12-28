import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the position button is beside the grey ear and brings the text back after a scroll
Future<void>
thePositionButtonIsBesideTheGreyEarAndBringsTheTextBackAfterAScroll(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.ear(tester).state, EarState.unavailable);
  await tab.follow.userDrag(tester, dy: 200);
  expect(tab.follow.indicatorText(tester), '$kEstimatedPositionLabel, off');
  await tab.follow.tapIndicator(tester);
  await tab.settle(tester);
  expect(tab.follow.indicatorText(tester), '$kEstimatedPositionLabel, on');
  tab.expectBackAt(tester, 1, estimatedBlock);
}
