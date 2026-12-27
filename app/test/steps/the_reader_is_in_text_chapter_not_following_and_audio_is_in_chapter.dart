import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader is in text chapter {10}, not following, and audio is in chapter {4}
Future<void> theReaderIsInTextChapterNotFollowingAndAudioIsInChapter(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final f = await openFollow(
    tester,
    chapters: param1.toInt(),
    audio: param2.toInt() - 1,
  );
  await f.readChapter(tester, param1.toInt() - 1);
  expect(followIndicatorText(tester), endsWith(', off'));
}
