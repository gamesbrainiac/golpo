// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_audio_is_in_an_unmatched_chapter.dart';
import './../../../steps/there_is_no_estimated_place_no_autoscroll_and_the_existing_note_is_shown.dart';
import './../../../steps/playback_pauses_or_the_sleep_timer_fires.dart';
import './../../../steps/the_estimated_place_stays_at_the_last_estimated_paragraph.dart';
import './../../../steps/playback_is_on_a_cast_speaker.dart';
import './../../../steps/the_audio_advances.dart';
import './../../../steps/the_estimated_place_and_autoscroll_behave_as_on_the_phone_speaker.dart';

void main() {
  group('''Estimate boundaries and fallbacks''', () {
    testWidgets('''Unmatched chapter''', (tester) async {
      await theAudioIsInAnUnmatchedChapter(tester);
      await thereIsNoEstimatedPlaceNoAutoscrollAndTheExistingNoteIsShown(
        tester,
      );
    });
    testWidgets('''Pause and sleep timer''', (tester) async {
      await playbackPausesOrTheSleepTimerFires(tester);
      await theEstimatedPlaceStaysAtTheLastEstimatedParagraph(tester);
    });
    testWidgets('''Casting''', (tester) async {
      await playbackIsOnACastSpeaker(tester);
      await theAudioAdvances(tester);
      await theEstimatedPlaceAndAutoscrollBehaveAsOnThePhoneSpeaker(tester);
    });
  });
}
