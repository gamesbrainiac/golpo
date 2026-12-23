import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: auto-scroll stops, the marker keeps tracking the estimate and the indicator is shown as off
Future<void>
autoscrollStopsTheMarkerKeepsTrackingTheEstimateAndTheIndicatorIsShownAsOff(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.indicatorText(tester), 'Estimated position  Off');
  final before = f.markerFraction(tester);
  expect(before, isNotNull, reason: 'the marker is still in view');
  final offset = f.offset(tester);
  await f.tick(tester, 20);
  expect(f.offset(tester), offset, reason: 'auto-scroll stopped');
  final after = f.markerFraction(tester);
  expect(after, isNotNull);
  expect(after, greaterThan(before!), reason: 'the marker kept moving');
  // Even when the audio goes on for minutes, nothing scrolls.
  await f.advance(tester, const Duration(minutes: 3));
  expect(f.offset(tester), offset);
  expect(f.indicatorText(tester), 'Estimated position  Off');
}
