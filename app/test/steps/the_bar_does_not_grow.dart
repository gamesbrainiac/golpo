import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the bar does not grow
Future<void> theBarDoesNotGrow(WidgetTester tester) async {
  final f = followScenario;
  for (var i = 0; i < 10; i++) {
    await f.play(tester, const Duration(milliseconds: 500));
    // What is left of an ordinary error of the reported position.
    expect(f.markerLength(tester), closeTo(f.markedLengths.single, 1));
  }
  expect(f.markerBlock(tester), f.markedBlock);
}
