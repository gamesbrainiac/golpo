import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the user opens a text chapter with no audio match
Future<void> theUserOpensATextChapterWithNoAudioMatch(
  WidgetTester tester,
) async {
  await openUnmatchedTextChapter(tester);
}
