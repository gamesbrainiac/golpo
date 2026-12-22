// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_chapter_is_matched_to_text_chapter_and_the_text_is_following.dart';
import './../../../steps/the_audio_advances_ten_minutes_within_chapter.dart';
import './../../../steps/the_reader_scrolls_so_the_estimated_paragraph_stays_in_view_and_no_sentence_or_word_is_highlighted.dart';
import './../../../steps/the_match_summary_and_the_correction_screen_are_displayed.dart';
import './../../../steps/they_mention_chapters_only_and_no_timestamptotext_mapping_is_shown.dart';

void main() {
  group('''Chapters are matched; positions inside them are only estimates''', () {
    testWidgets('''Playback inside a chapter''', (tester) async {
      await audioChapterIsMatchedToTextChapterAndTheTextIsFollowing(
        tester,
        3,
        3,
      );
      await theAudioAdvancesTenMinutesWithinChapter(tester, 3);
      await theReaderScrollsSoTheEstimatedParagraphStaysInViewAndNoSentenceOrWordIsHighlighted(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''No alignment claims''', (tester) async {
      await theMatchSummaryAndTheCorrectionScreenAreDisplayed(tester);
      await theyMentionChaptersOnlyAndNoTimestamptotextMappingIsShown(tester);
    }, tags: ['wip']);
  });
}
