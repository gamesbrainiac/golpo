// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_chapter_is_matched_to_text_chapter.dart';
import './../../../steps/listening_finds_the_words_in_text_chapter.dart';
import './../../../steps/a_line_says_that_this_sounds_like_chapter_and_no_match_has_changed.dart';
import './../../../steps/the_line_suggests_text_chapter_for_audio_chapter.dart';
import './../../../steps/the_listener_chooses.dart';
import './../../../steps/audio_chapter_is_matched_to_text_chapter_as_a_correction_by_the_listener_with_undo.dart';
import './../../../steps/the_line_goes_away_and_does_not_come_back_for_this_chapter_while_the_player_stays_open.dart';

void main() {
  group('''Another chapter is only suggested''', () {
    testWidgets('''Found in the next chapter''', (tester) async {
      await audioChapterIsMatchedToTextChapter(tester, 6, 6);
      await listeningFindsTheWordsInTextChapter(tester, 7);
      await aLineSaysThatThisSoundsLikeChapterAndNoMatchHasChanged(tester, 7);
    }, tags: ['wip']);
    testWidgets('''Suggestion accepted''', (tester) async {
      await theLineSuggestsTextChapterForAudioChapter(tester, 7, 6);
      await theListenerChooses(tester, 'Match this chapter');
      await audioChapterIsMatchedToTextChapterAsACorrectionByTheListenerWithUndo(
        tester,
        6,
        7,
      );
    }, tags: ['wip']);
    testWidgets('''Suggestion refused''', (tester) async {
      await theListenerChooses(tester, 'Not now');
      await theLineGoesAwayAndDoesNotComeBackForThisChapterWhileThePlayerStaysOpen(
        tester,
      );
    }, tags: ['wip']);
  });
}
