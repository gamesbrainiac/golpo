// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_is_in_chapter_and_the_reader_shows_text_chapter_matched_to_audio_chapter.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/playback_seeks_to_the_start_of_audio_chapter_and_the_reader_resumes_following.dart';
import './../../../steps/the_reader_shows_the_chapter_matched_to_the_playing_audio_chapter.dart';
import './../../../steps/the_action_is_not_shown.dart';
import './../../../steps/the_reader_shows_a_text_chapter_with_no_audio_match.dart';
import './../../../steps/the_action_is_not_shown_and_a_note_says.dart';

void main() {
  group('''Listen from this chapter''', () {
    testWidgets('''Jump audio to the text''', (tester) async {
      await audioIsInChapterAndTheReaderShowsTextChapterMatchedToAudioChapter(
        tester,
        4,
        10,
        10,
      );
      await theUserTaps(tester, 'Listen from this chapter');
      await playbackSeeksToTheStartOfAudioChapterAndTheReaderResumesFollowing(
        tester,
        10,
      );
    }, tags: ['wip']);
    testWidgets('''Not offered when already there''', (tester) async {
      await theReaderShowsTheChapterMatchedToThePlayingAudioChapter(tester);
      await theActionIsNotShown(tester);
    }, tags: ['wip']);
    testWidgets('''Unmatched text chapter''', (tester) async {
      await theReaderShowsATextChapterWithNoAudioMatch(tester);
      await theActionIsNotShownAndANoteSays(
        tester,
        'No matching audio chapter',
      );
    }, tags: ['wip']);
  });
}
