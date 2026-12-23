import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: audio is in chapter {4} and the reader shows text chapter {10} matched to audio chapter {10}
Future<void> audioIsInChapterAndTheReaderShowsTextChapterMatchedToAudioChapter(
  WidgetTester tester,
  num param1,
  num param2,
  num param3,
) async {
  expect(param3, param2, reason: 'text chapters match audio one to one');
  final f = await openFollow(
    tester,
    chapters: param2.toInt(),
    audio: param1.toInt() - 1,
  );
  await f.readChapter(tester, param2.toInt() - 1);
}
