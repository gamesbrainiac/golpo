// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_and_scrolled_below_the_top.dart';
import './../../../steps/the_user_swipes_down_inside_the_text_area.dart';
import './../../../steps/the_text_scrolls.dart';
import './../../../steps/the_player_stays_open.dart';
import './../../../steps/the_text_tab_is_open_on_a_text_with_chapters.dart';
import './../../../steps/the_user_opens_the_text_contents.dart';
import './../../../steps/a_list_of_the_chapters_opens_with_the_current_chapter_highlighted.dart';
import './../../../steps/choosing_the_third_chapter_jumps_to_it.dart';
import './../../../steps/the_text_tab_is_open_on_a_txt_with_no_detectable_chapters.dart';
import './../../../steps/the_contents_list_shows_a_single_entry.dart';

void main() {
  group('''Reader chrome and gestures''', () {
    testWidgets('''Scroll without dismissing''', (tester) async {
      await theTextTabIsOpenAndScrolledBelowTheTop(tester);
      await theUserSwipesDownInsideTheTextArea(tester);
      await theTextScrolls(tester);
      await thePlayerStaysOpen(tester);
    }, tags: ['wip']);
    testWidgets('''Contents list''', (tester) async {
      await theTextTabIsOpenOnATextWithChapters(tester, 3);
      await theUserOpensTheTextContents(tester);
      await aListOfTheChaptersOpensWithTheCurrentChapterHighlighted(tester, 3);
      await choosingTheThirdChapterJumpsToIt(tester);
    }, tags: ['wip']);
    testWidgets('''Contents unavailable''', (tester) async {
      await theTextTabIsOpenOnATxtWithNoDetectableChapters(tester);
      await theUserOpensTheTextContents(tester);
      await theContentsListShowsASingleEntry(tester, 'Whole text');
    }, tags: ['wip']);
  });
}
