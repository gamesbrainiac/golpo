// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_switch_is_on_and_the_text_was_left_at_a_place_the_listener_had_scrolled_to.dart';
import './../../../steps/the_listener_opens_the_text_tab_again.dart';
import './../../../steps/the_text_is_at_the_estimated_place_and_follows_the_audio.dart';

void main() {
  group('''Opening the Text tab follows the audio''', () {
    testWidgets('''Opening the text follows the audio''', (tester) async {
      await theSwitchIsOnAndTheTextWasLeftAtAPlaceTheListenerHadScrolledTo(
        tester,
      );
      await theListenerOpensTheTextTabAgain(tester);
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
  });
}
