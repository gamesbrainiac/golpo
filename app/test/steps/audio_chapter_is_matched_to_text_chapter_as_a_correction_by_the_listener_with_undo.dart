import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/listening_tab_harness.dart';

/// Usage: audio chapter {6} is matched to text chapter {7} as a correction by the listener, with Undo
Future<void>
audioChapterIsMatchedToTextChapterAsACorrectionByTheListenerWithUndo(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final tab = listeningTab;
  final audio = param1.toInt() - 1;
  final row = tab.review.rows[audio];
  expect(row.text, param2 - 1);
  expect(row.manual, isTrue);
  expect(find.byKey(chapterSuggestionKey), findsNothing);
  await tab.tapText(tester, 'Undo');
  expect(tab.review.rows[audio].text, audio);
}
