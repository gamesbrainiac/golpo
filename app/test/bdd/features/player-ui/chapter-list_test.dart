// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_with_chapters.dart';
import './../../../steps/the_user_taps_the_chapter_button.dart';
import './../../../steps/a_list_of_chapters_opens_with_the_current_one_highlighted_and_scrolled_into_view.dart';
import './../../../steps/the_chapter_list_is_open.dart';
import './../../../steps/the_user_taps_chapter.dart';
import './../../../steps/playback_starts_at_chapter_and_the_list_closes.dart';

void main() {
  group('''Chapter list''', () {
    testWidgets('''Open the chapter list''', (tester) async {
      await aBookWithChapters(tester, 12);
      await theUserTapsTheChapterButton(tester);
      await aListOfChaptersOpensWithTheCurrentOneHighlightedAndScrolledIntoView(
        tester,
        12,
      );
    }, tags: ['wip']);
    testWidgets('''Jump to a chapter''', (tester) async {
      await theChapterListIsOpen(tester);
      await theUserTapsChapter(tester, 7);
      await playbackStartsAtChapterAndTheListCloses(tester, 7);
    }, tags: ['wip']);
  });
}
