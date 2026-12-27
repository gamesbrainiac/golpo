// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_device_supports_recognition_in_the_texts_language_and_the_language_data_is_there.dart';
import './../../../steps/the_listener_turns_the_switch_on.dart';
import './../../../steps/it_is_on_without_a_download_question.dart';
import './../../../steps/the_device_runs_in_a_language_it_cannot_recognise_and_a_linked_text_is_in_a_language_that_is_ready.dart';
import './../../../steps/the_system_offers_no_recognition_on_the_device.dart';
import './../../../steps/the_listener_looks_at_the_switch.dart';
import './../../../steps/it_cannot_be_turned_on_and_the_text_says_that_this_device_or_system_version_cannot_do_it.dart';
import './../../../steps/the_text_is_in_a_language_the_device_cannot_recognise.dart';
import './../../../steps/the_listener_opens_the_text_tab_with_the_switch_on.dart';
import './../../../steps/says_that_this_device_does_not_recognise_that_language_and_no_recognition_runs.dart';

void main() {
  group('''The switch says what the device can do''', () {
    testWidgets('''Ready at once''', (tester) async {
      await theDeviceSupportsRecognitionInTheTextsLanguageAndTheLanguageDataIsThere(
        tester,
      );
      await theListenerTurnsTheSwitchOn(tester);
      await itIsOnWithoutADownloadQuestion(tester);
    });
    testWidgets('''Device language without recognition''', (tester) async {
      await theDeviceRunsInALanguageItCannotRecogniseAndALinkedTextIsInALanguageThatIsReady(
        tester,
      );
      await theListenerTurnsTheSwitchOn(tester);
      await itIsOnWithoutADownloadQuestion(tester);
    });
    testWidgets('''Device cannot recognise speech by itself''', (tester) async {
      await theSystemOffersNoRecognitionOnTheDevice(tester);
      await theListenerLooksAtTheSwitch(tester);
      await itCannotBeTurnedOnAndTheTextSaysThatThisDeviceOrSystemVersionCannotDoIt(
        tester,
      );
    });
    testWidgets('''Language is not supported''', (tester) async {
      await theTextIsInALanguageTheDeviceCannotRecognise(tester);
      await theListenerOpensTheTextTabWithTheSwitchOn(tester);
      await saysThatThisDeviceDoesNotRecogniseThatLanguageAndNoRecognitionRuns(
        tester,
        'Find my place',
      );
    }, tags: ['wip']);
  });
}
