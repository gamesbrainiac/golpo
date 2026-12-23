import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: auto-scroll behaves as in portrait
///
/// The text scrolled by itself, never twice within 2 seconds, and the
/// estimated paragraph is in view with the marker beside it.
Future<void> autoscrollBehavesAsInPortrait(WidgetTester tester) async {
  final f = followScenario;
  expect(f.scrollsSoFar, greaterThanOrEqualTo(1));
  expectScrollsSpacedAtLeastTwoSeconds(f);
  final y = f.markerFraction(tester);
  expect(y, isNotNull, reason: 'the marker is in view');
  expect(y, inInclusiveRange(0.0, 1.0));
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
  expect(f.indicatorText(tester), 'Estimated position  On');
  expect(f.controller.location, isNot(f.marked));
}
