import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated place and auto-scroll behave as on the phone speaker
Future<void> theEstimatedPlaceAndAutoscrollBehaveAsOnThePhoneSpeaker(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.scrollsSoFar, greaterThanOrEqualTo(1));
  expectScrollsSpacedAtLeastTwoSeconds(f);
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
  expect(f.markerFraction(tester), inInclusiveRange(0.0, 1.0));
  expect(f.controller.location, isNot(f.marked));
}
