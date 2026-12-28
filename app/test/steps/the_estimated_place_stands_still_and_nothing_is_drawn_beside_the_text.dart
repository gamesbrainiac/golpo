import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated place stands still and nothing is drawn beside the text
Future<void> theEstimatedPlaceStandsStillAndNothingIsDrawnBesideTheText(
  WidgetTester tester,
) async {
  final f = followScenario;
  final at = f.controller.markerListenable.value!.fraction;
  for (var i = 0; i < 10; i++) {
    await f.play(tester, const Duration(milliseconds: 500));
    // What is left of an ordinary error of the reported position.
    expect(f.controller.markerListenable.value!.fraction, closeTo(at, 0.02));
  }
  expect(f.markerBlock(tester), f.markedBlock);
  expectNothingBesideText(tester);
}
