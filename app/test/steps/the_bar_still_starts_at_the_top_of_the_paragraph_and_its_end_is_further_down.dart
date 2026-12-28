import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the bar still starts at the top of the paragraph and its end is further down
Future<void> theBarStillStartsAtTheTopOfTheParagraphAndItsEndIsFurtherDown(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markerBlock(tester), f.markedBlock);
  expect(
    f.markerRect(tester)!.top,
    closeTo(f.textRect(tester, f.markedBlock!).top, 0.01),
  );
  // Further down every half second, not once a second.
  for (var i = 1; i < f.markedLengths.length; i++) {
    expect(f.markedLengths[i], greaterThan(f.markedLengths[i - 1]));
  }
}
