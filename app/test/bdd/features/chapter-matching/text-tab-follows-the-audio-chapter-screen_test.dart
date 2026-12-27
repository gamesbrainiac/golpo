// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_following_and_chapter_ends.dart';
import './../../../steps/playback_enters_chapter.dart';
import './../../../steps/the_reader_shows_the_start_of_text_chapter_the_estimated_paragraph_after_a_seek_into_the_middle_of_a_chapter_and_announces_the_change_politely.dart';
import './../../../steps/the_reader_is_following.dart';
import './../../../steps/its_icon_says_so_by_shape_and_accent_colour_and_its_spoken_name_is_or.dart';

void main() {
  group('''Text tab follows the audio chapter''', () {
    testWidgets('''Audio advances to the next chapter''', (tester) async {
      await theTextTabIsFollowingAndChapterEnds(tester, 3);
      await playbackEntersChapter(tester, 4);
      await theReaderShowsTheStartOfTextChapterTheEstimatedParagraphAfterASeekIntoTheMiddleOfAChapterAndAnnouncesTheChangePolitely(
        tester,
        4,
      );
    });
    testWidgets('''Indicator visible''', (tester) async {
      await theReaderIsFollowing(tester);
      await itsIconSaysSoByShapeAndAccentColourAndItsSpokenNameIsOr(
        tester,
        'Following the audio chapter',
        'Estimated position',
      );
    });
  });
}
