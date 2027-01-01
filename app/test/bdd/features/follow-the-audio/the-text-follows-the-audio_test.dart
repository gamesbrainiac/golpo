// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_audio_of_a_mapped_part_plays_and_the_text_follows.dart';
import './../../../steps/the_sentence_being_read_is_marked_and_the_page_moves_before_it_leaves_the_screen.dart';
import './../../../steps/the_listener_chooses_to_listen_from_a_sentence_of_a_mapped_part.dart';
import './../../../steps/the_audio_continues_at_the_start_of_that_sentence.dart';
import './../../../steps/the_listener_presses_play_or_pause_in_a_mapped_part.dart';
import './../../../steps/the_place_comes_from_the_map_and_the_systems_recogniser_is_not_started.dart';
import './../../../steps/a_screen_reader_is_on_and_the_text_follows_the_audio.dart';
import './../../../steps/the_change_of_the_marked_sentence_is_not_announced.dart';

void main() {
  group('''The text follows the audio''', () {
    testWidgets('''The mark moves with the narrator''', (tester) async {
      await theAudioOfAMappedPartPlaysAndTheTextFollows(tester);
      await theSentenceBeingReadIsMarkedAndThePageMovesBeforeItLeavesTheScreen(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Listen from a sentence''', (tester) async {
      await theListenerChoosesToListenFromASentenceOfAMappedPart(tester);
      await theAudioContinuesAtTheStartOfThatSentence(tester);
    }, tags: ['wip']);
    testWidgets('''No listening where a map exists''', (tester) async {
      await theListenerPressesPlayOrPauseInAMappedPart(tester);
      await thePlaceComesFromTheMapAndTheSystemsRecogniserIsNotStarted(tester);
    }, tags: ['wip']);
    testWidgets('''A screen reader is not interrupted''', (tester) async {
      await aScreenReaderIsOnAndTheTextFollowsTheAudio(tester);
      await theChangeOfTheMarkedSentenceIsNotAnnounced(tester);
    }, tags: ['wip']);
  });
}
