// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_is_in_a_language_the_device_cannot_recognise.dart';
import './../../../steps/the_listener_opens_the_text_tab_with_the_switch_on.dart';
import './../../../steps/the_position_button_is_beside_the_grey_ear_and_brings_the_text_back_after_a_scroll.dart';
import './../../../steps/the_switch_is_on_and_the_text_tab_is_showing.dart';
import './../../../steps/the_audio_enters_a_chapter_without_a_matching_text.dart';
import './../../../steps/the_red_position_button_is_beside_the_ear_and_goes_in_the_next_chapter_with_a_text.dart';

void main() {
  group('''Where the position button stays''', () {
    testWidgets('''The ear cannot work with this text''', (tester) async {
      await theTextIsInALanguageTheDeviceCannotRecognise(tester);
      await theListenerOpensTheTextTabWithTheSwitchOn(tester);
      await thePositionButtonIsBesideTheGreyEarAndBringsTheTextBackAfterAScroll(
        tester,
      );
    });
    testWidgets('''Audio chapter without a text while listening works''', (
      tester,
    ) async {
      await theSwitchIsOnAndTheTextTabIsShowing(tester);
      await theAudioEntersAChapterWithoutAMatchingText(tester);
      await theRedPositionButtonIsBesideTheEarAndGoesInTheNextChapterWithAText(
        tester,
      );
    });
  });
}
