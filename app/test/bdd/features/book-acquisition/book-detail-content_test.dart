// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_narrator_chapters_a_description_and_a_length_of_hours.dart';
import './../../../steps/the_screen_shows_the_cover_the_chapters_the_description_and_the_primary_action.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_no_narrator_no_chapters_and_no_description.dart';
import './../../../steps/the_narrator_chapters_and_description_areas_are_not_rendered.dart';
import './../../../steps/the_screen_has_no_empty_heading.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_chapters_one_titled.dart';
import './../../../steps/the_chapter_list_shows_the_first_chapters_and_the_control.dart';
import './../../../steps/the_chapter_title_is_displayed_as_plain_text.dart';
import './../../../steps/a_phone_points_wide_at_text_scale.dart';
import './../../../steps/all_content_reflows_without_clipping.dart';
import './../../../steps/every_action_is_reachable_by_scrolling.dart';

void main() {
  group('''Book detail content''', () {
    testWidgets('''Full detail''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithANarratorChaptersADescriptionAndALengthOfHours(
        tester,
        'Dracula',
        'Mock Store',
        'Alex Clarke',
        24,
        12,
      );
      await theScreenShowsTheCoverTheChaptersTheDescriptionAndThePrimaryAction(
        tester,
        'Dracula',
        'Bram Stoker',
        'Alex Clarke',
        '12 h',
        'Use 1 credit',
      );
    }, tags: ['wip']);
    testWidgets('''Optional fields absent''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithNoNarratorNoChaptersAndNoDescription(
        tester,
        'Bare Tale',
        'Mock Store',
      );
      await theNarratorChaptersAndDescriptionAreasAreNotRendered(tester);
      await theScreenHasNoEmptyHeading(tester);
    }, tags: ['wip']);
    testWidgets('''Chapters are bounded''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithChaptersOneTitled(
        tester,
        'War and Peace',
        'Mock Store',
        400,
        '<b>Book One</b>',
      );
      await theChapterListShowsTheFirstChaptersAndTheControl(
        tester,
        10,
        'Show all chapters',
      );
      await theChapterTitleIsDisplayedAsPlainText(tester, '<b>Book One</b>');
    }, tags: ['wip']);
    testWidgets('''Large text''', (tester) async {
      await aPhonePointsWideAtTextScale(tester, 320, 200);
      await theBookDetailScreenOfFromIsOpenWithANarratorChaptersADescriptionAndALengthOfHours(
        tester,
        'Dracula',
        'Mock Store',
        'Alex Clarke',
        24,
        12,
      );
      await allContentReflowsWithoutClipping(tester);
      await everyActionIsReachableByScrolling(tester);
    }, tags: ['wip']);
  });
}
