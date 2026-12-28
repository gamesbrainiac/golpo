import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the reader is following in a paragraph that is longer than the page
Future<void> theReaderIsFollowingInAParagraphThatIsLongerThanThePage(
  WidgetTester tester,
) async {
  final f = await openAutoScroll(
    tester,
    positionMs: 3 * 60 * 1000,
    texts: longParagraphChapters(),
  );
  await f.play(tester, const Duration(seconds: 3));
  expect(f.markerBlock(tester), f.global(1, 1));
  expect(
    f.textRect(tester, f.global(1, 1)).height,
    greaterThan(2 * tester.view.physicalSize.height),
  );
}
