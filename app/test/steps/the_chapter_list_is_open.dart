import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/chapter_list_sheet.dart';

import '../support/player_ui_harness.dart';
import 'a_book_with_chapters.dart';
import 'the_user_taps_the_chapter_button.dart';

/// Usage: the chapter list is open
Future<void> theChapterListIsOpen(WidgetTester tester) async {
  if (!playerScenario.loaded) await aBookWithChapters(tester, 12);
  await theUserTapsTheChapterButton(tester);
  expect(find.byKey(chapterListKey), findsOneWidget);
}
