// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_turns_on_and_the_speech_data_is_not_on_the_device.dart';
import './../../../steps/golpo_names_its_size_and_its_source_and_downloads_nothing_before_the_listener_agrees.dart';
import './../../../steps/the_downloaded_speech_data_is_not_the_expected_file.dart';
import './../../../steps/it_is_deleted_unopened_and_the_listener_can_try_again.dart';
import './../../../steps/the_text_of_a_book_is_in_a_language_golpo_has_no_speech_data_for.dart';
import './../../../steps/golpo_says_so_in_place_of_the_offer_and_the_estimate_stays.dart';

void main() {
  group('''Speech data is asked for once''', () {
    testWidgets('''The question names the size and the source''', (
      tester,
    ) async {
      await theListenerTurnsOnAndTheSpeechDataIsNotOnTheDevice(
        tester,
        'Follow the audio',
      );
      await golpoNamesItsSizeAndItsSourceAndDownloadsNothingBeforeTheListenerAgrees(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Changed speech data is not used''', (tester) async {
      await theDownloadedSpeechDataIsNotTheExpectedFile(tester);
      await itIsDeletedUnopenedAndTheListenerCanTryAgain(tester);
    }, tags: ['wip']);
    testWidgets('''A language without speech data''', (tester) async {
      await theTextOfABookIsInALanguageGolpoHasNoSpeechDataFor(tester);
      await golpoSaysSoInPlaceOfTheOfferAndTheEstimateStays(tester);
    }, tags: ['wip']);
  });
}
