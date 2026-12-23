import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader shows a text chapter with no audio match
Future<void> theReaderShowsATextChapterWithNoAudioMatch(
  WidgetTester tester,
) async {
  await openUnmatchedTextChapter(tester);
}
