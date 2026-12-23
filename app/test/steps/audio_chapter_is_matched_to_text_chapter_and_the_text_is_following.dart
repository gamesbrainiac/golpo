import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: audio chapter {3} is matched to text chapter {3} and the text is following
///
/// The audio is in audio chapter [param1] (one-based), which the matches pair
/// with text chapter [param2]; the rest of the chapters pair in order.
Future<void> audioChapterIsMatchedToTextChapterAndTheTextIsFollowing(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final audio = param1.toInt() - 1;
  final text = param2.toInt() - 1;
  final matches = <int?>[for (var i = 0; i < 6; i++) i == audio ? text : i];
  final f = await openAutoScroll(
    tester,
    audio: audio,
    matches: matches,
    positionMs: 60 * 1000,
  );
  await f.tick(tester, 3);
  expect(f.title(tester), 'Title $text');
  expect(f.indicatorText(tester), 'Estimated position  On');
  f.marked = f.controller.location;
  f.markedBlock = f.markerBlock(tester);
}
