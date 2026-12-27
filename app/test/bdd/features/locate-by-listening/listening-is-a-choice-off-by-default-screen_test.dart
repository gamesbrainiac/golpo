// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_opens_settings_for_the_first_time.dart';
import './../../../steps/is_off_and_the_sentence_beside_it_says_what_it_does_and_that_the_audio_stays_on_this_device.dart';
import './../../../steps/the_switch_is_off_and_the_text_tab_is_showing.dart';
import './../../../steps/the_listener_pauses.dart';
import './../../../steps/no_audio_is_read_for_recognition_and_is_not_shown.dart';

void main() {
  group('''Listening is a choice, off by default''', () {
    testWidgets('''Off after installation''', (tester) async {
      await theListenerOpensSettingsForTheFirstTime(tester);
      await isOffAndTheSentenceBesideItSaysWhatItDoesAndThatTheAudioStaysOnThisDevice(
        tester,
        'Find the place by listening',
      );
    }, tags: ['wip']);
    testWidgets('''Nothing runs while the switch is off''', (tester) async {
      await theSwitchIsOffAndTheTextTabIsShowing(tester);
      await theListenerPauses(tester);
      await noAudioIsReadForRecognitionAndIsNotShown(tester, 'Find my place');
    }, tags: ['wip']);
  });
}
