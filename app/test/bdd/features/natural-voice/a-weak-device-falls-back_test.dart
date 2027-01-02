// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['natural-voice', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/making_two_sentences_in_a_row_takes_nearly_as_long_as_reading_them.dart';
import './../../../steps/the_voice_of_the_device_goes_on_with_the_next_sentence_and_golpo_says_once_that_this_device_is_too_slow_for_the_natural_voice.dart';
import './../../../steps/the_natural_voice_fails_before_the_first_sentence.dart';
import './../../../steps/the_voice_of_the_device_reads_the_summary_from_the_beginning.dart';

void main() {
  group('''A weak device falls back''', () {
    testWidgets('''The device is too slow''', (tester) async {
      await makingTwoSentencesInARowTakesNearlyAsLongAsReadingThem(tester);
      await theVoiceOfTheDeviceGoesOnWithTheNextSentenceAndGolpoSaysOnceThatThisDeviceIsTooSlowForTheNaturalVoice(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The voice cannot be loaded''', (tester) async {
      await theNaturalVoiceFailsBeforeTheFirstSentence(tester);
      await theVoiceOfTheDeviceReadsTheSummaryFromTheBeginning(tester);
    }, tags: ['wip']);
  });
}
