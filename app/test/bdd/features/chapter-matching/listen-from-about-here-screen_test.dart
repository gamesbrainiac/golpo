// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_is_paused_in_chapter_and_the_reader_shows_paragraph_of_its_matched_chapter.dart';
import './../../../steps/the_user_taps_it_and_chooses.dart';
import './../../../steps/the_audio_position_moves_to_the_estimated_time_of_paragraph_and_playback_stays_paused.dart';
import './../../../steps/the_reader_shows_a_text_chapter_with_no_audio_match.dart';
import './../../../steps/is_not_offered.dart';

void main() {
  group('''Listen from about here''', () {
    testWidgets('''Seek from the text''', (tester) async {
      await audioIsPausedInChapterAndTheReaderShowsParagraphOfItsMatchedChapter(
        tester,
        4,
        50,
      );
      await theUserTapsItAndChooses(tester, 'Listen from about here');
      await theAudioPositionMovesToTheEstimatedTimeOfParagraphAndPlaybackStaysPaused(
        tester,
        50,
      );
    }, tags: ['wip']);
    testWidgets('''Unmatched text chapter offers no listen action''', (
      tester,
    ) async {
      await theReaderShowsATextChapterWithNoAudioMatch(tester);
      await isNotOffered(tester, 'Listen from about here');
    }, tags: ['wip']);
  });
}
