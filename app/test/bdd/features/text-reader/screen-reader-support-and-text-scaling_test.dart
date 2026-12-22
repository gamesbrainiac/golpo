// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_text_tab_is_open_on_a_text_with_chapter_and_section_headings.dart';
import './../../../steps/a_screen_reader_user_navigates_by_heading.dart';
import './../../../steps/each_chapter_and_section_heading_is_reachable_as_a_heading.dart';
import './../../../steps/the_text_tab_is_open_on_chapter_of_a_text.dart';
import './../../../steps/the_text_tab_moves_to_chapter_titled.dart';
import './../../../steps/a_polite_announcement_states.dart';
import './../../../steps/the_text_scale_is_percent.dart';
import './../../../steps/the_text_tab_is_open.dart';
import './../../../steps/the_transport_controls_remain_visible.dart';
import './../../../steps/the_text_area_scrolls.dart';
import './../../../steps/the_text_tab_shows_an_image_without_alternative_text_as_the2nd_image.dart';
import './../../../steps/a_screen_reader_focuses_the_image.dart';
import './../../../steps/it_is_exposed_as.dart';

void main() {
  group('''Screen reader support and text scaling''', () {
    testWidgets('''Headings navigable''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theTextTabIsOpenOnATextWithChapterAndSectionHeadings(tester);
      await aScreenReaderUserNavigatesByHeading(tester);
      await eachChapterAndSectionHeadingIsReachableAsAHeading(tester);
    }, tags: ['wip']);
    testWidgets('''Chapter change announced''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theTextTabIsOpenOnChapterOfAText(tester, 6);
      await theTextTabMovesToChapterTitled(tester, 7, 'The Letter');
      await aPoliteAnnouncementStates(tester, 'Chapter 7, The Letter');
    }, tags: ['wip']);
    testWidgets('''Large system text''', (tester) async {
      await theTextScaleIsPercent(tester, 200);
      await theTextTabIsOpen(tester);
      await theTransportControlsRemainVisible(tester);
      await theTextAreaScrolls(tester);
    }, tags: ['wip']);
    testWidgets('''Image without alt text''', (tester) async {
      await theTextTabShowsAnImageWithoutAlternativeTextAsThe2ndImage(tester);
      await aScreenReaderFocusesTheImage(tester);
      await itIsExposedAs(tester, 'Illustration 2');
    }, tags: ['wip']);
  });
}
