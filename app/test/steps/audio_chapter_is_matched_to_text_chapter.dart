import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: audio chapter {6} is matched to text chapter {6}
Future<void> audioChapterIsMatchedToTextChapter(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final tab = await openListeningTab(tester, audio: param1.toInt() - 1);
  expect(tab.review.rows[param1.toInt() - 1].text, param2 - 1);
}
