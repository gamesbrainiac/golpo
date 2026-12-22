// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_reader_is_in_text_chapter_not_following_and_audio_is_in_chapter.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_reader_shows_text_chapter_at_the_estimated_paragraph_and_the_indicator_is_shown_as_on.dart';
import './../../../steps/the_reader_is_following.dart';
import './../../../steps/following_turns_off_and_the_text_stays_where_it_is.dart';
import './../../../steps/audio_is_in_with_no_match.dart';
import './../../../steps/the_reader_is_open.dart';
import './../../../steps/the_indicator_is_disabled_with_the_explanatory_label.dart';

void main() {
  group('''Turning follow back on''', () {
    testWidgets('''Tap the indicator''', (tester) async {
      await theReaderIsInTextChapterNotFollowingAndAudioIsInChapter(
        tester,
        10,
        4,
      );
      await theUserTaps(tester, 'Estimated position');
      await theReaderShowsTextChapterAtTheEstimatedParagraphAndTheIndicatorIsShownAsOn(
        tester,
        4,
      );
    }, tags: ['wip']);
    testWidgets('''Tap the indicator while following''', (tester) async {
      await theReaderIsFollowing(tester);
      await theUserTaps(tester, 'Estimated position');
      await followingTurnsOffAndTheTextStaysWhereItIs(tester);
    }, tags: ['wip']);
    testWidgets('''Audio chapter without text''', (tester) async {
      await audioIsInWithNoMatch(tester, 'Opening credits');
      await theReaderIsOpen(tester);
      await theIndicatorIsDisabledWithTheExplanatoryLabel(tester);
    }, tags: ['wip']);
  });
}
