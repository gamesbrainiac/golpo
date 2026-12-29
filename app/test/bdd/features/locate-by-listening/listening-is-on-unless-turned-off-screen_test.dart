// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_opens_settings_for_the_first_time.dart';
import './../../../steps/is_on_the_sentence_beside_it_says_what_it_does_and_that_the_audio_stays_on_this_device_and_settings_says_that_golpo_asks_before_it_listens.dart';
import './../../../steps/the_switch_is_off_and_the_text_tab_is_showing.dart';
import './../../../steps/the_listener_pauses.dart';
import './../../../steps/no_audio_is_read_for_recognition_and_nothing_in_the_text_has_moved.dart';

void main() {
  group('''Listening is on unless turned off''', () {
    testWidgets('''On after installation''', (tester) async {
      await theListenerOpensSettingsForTheFirstTime(tester);
      await isOnTheSentenceBesideItSaysWhatItDoesAndThatTheAudioStaysOnThisDeviceAndSettingsSaysThatGolpoAsksBeforeItListens(
        tester,
        'Find the place by listening',
      );
    });
    testWidgets('''Nothing runs while the switch is off''', (tester) async {
      await theSwitchIsOffAndTheTextTabIsShowing(tester);
      await theListenerPauses(tester);
      await noAudioIsReadForRecognitionAndNothingInTheTextHasMoved(tester);
    });
  });
}
