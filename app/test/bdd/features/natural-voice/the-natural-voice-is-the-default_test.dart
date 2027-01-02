// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['natural-voice', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_natural_voice_is_on_the_device_and_the_listener_taps_on_an_english_summary.dart';
import './../../../steps/the_natural_voice_reads_it_from_the_first_sentence_to_the_last.dart';
import './../../../steps/the_listener_taps_on_a_summary_that_is_not_in_english.dart';
import './../../../steps/the_voice_of_the_device_reads_it_and_golpo_does_not_offer_the_natural_voice.dart';
import './../../../steps/the_listener_chooses_in_settings.dart';
import './../../../steps/every_summary_is_read_with_the_voice_of_the_device_and_no_download_is_offered.dart';

void main() {
  group('''The natural voice is the default''', () {
    testWidgets('''A summary is read with the natural voice''', (tester) async {
      await theNaturalVoiceIsOnTheDeviceAndTheListenerTapsOnAnEnglishSummary(
        tester,
        'Read aloud',
      );
      await theNaturalVoiceReadsItFromTheFirstSentenceToTheLast(tester);
    }, tags: ['wip']);
    testWidgets('''A summary in another language''', (tester) async {
      await theListenerTapsOnASummaryThatIsNotInEnglish(tester, 'Read aloud');
      await theVoiceOfTheDeviceReadsItAndGolpoDoesNotOfferTheNaturalVoice(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The listener prefers the voice of the device''', (
      tester,
    ) async {
      await theListenerChoosesInSettings(tester, 'This device\'s voice');
      await everySummaryIsReadWithTheVoiceOfTheDeviceAndNoDownloadIsOffered(
        tester,
      );
    }, tags: ['wip']);
  });
}
