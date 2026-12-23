import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader shows the chapter matched to the playing audio chapter
Future<void> theReaderShowsTheChapterMatchedToThePlayingAudioChapter(
  WidgetTester tester,
) async {
  final f = await openFollow(tester, audio: 3);
  await f.readChapter(tester, 3);
}
