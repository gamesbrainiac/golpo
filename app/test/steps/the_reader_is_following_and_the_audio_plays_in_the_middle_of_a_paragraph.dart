import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the reader is following and the audio plays in the middle of a paragraph
///
/// One paragraph is a minute of audio; it is half read.
Future<void> theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(
  WidgetTester tester,
) async {
  final f = await openAutoScroll(
    tester,
    positionMs: 5 * 60 * 1000 + 30 * 1000,
    texts: tallChapters(),
  );
  await f.play(tester, const Duration(seconds: 3));
  f.markedBlock = f.markerBlock(tester);
  expect(f.markedBlock, f.global(1, 5));
}
