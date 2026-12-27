import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the line suggests text chapter {7} for audio chapter {6}
Future<void> theLineSuggestsTextChapterForAudioChapter(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  await openChapterSuggestion(
    tester,
    audio: param2.toInt() - 1,
    text: param1.toInt() - 1,
  );
}
