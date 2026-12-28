// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_in_portrait_while_a_book_plays.dart';
import './../../../steps/the_user_scrolls_to_the_end_of_the_text.dart';
import './../../../steps/the_text_was_visible_under_the_panel_on_the_way.dart';
import './../../../steps/its_last_line_ends_above_the_panel.dart';
import './../../../steps/the_reader_is_following_in_portrait_with_the_controls_over_the_text.dart';
import './../../../steps/the_audio_advances_past_the_last_line_above_the_panel.dart';
import './../../../steps/the_followed_line_is_above_the_panel.dart';
import './../../../steps/every_control_of_the_player_is_on_the_panel_with_its_spoken_label.dart';
import './../../../steps/every_control_still_is_at_percent_text.dart';
import './../../../steps/the_system_asks_for_high_contrast.dart';
import './../../../steps/nothing_of_the_text_shows_through_the_panel.dart';

void main() {
  group('''Player controls over the text''', () {
    testWidgets('''The text goes on under the panel''', (tester) async {
      await theTextTabIsOpenInPortraitWhileABookPlays(tester);
      await theUserScrollsToTheEndOfTheText(tester);
      await theTextWasVisibleUnderThePanelOnTheWay(tester);
      await itsLastLineEndsAboveThePanel(tester);
    });
    testWidgets('''The followed line stays above the panel''', (tester) async {
      await theReaderIsFollowingInPortraitWithTheControlsOverTheText(tester);
      await theAudioAdvancesPastTheLastLineAboveThePanel(tester);
      await theFollowedLineIsAboveThePanel(tester);
    });
    testWidgets('''Every control is on the panel''', (tester) async {
      await theTextTabIsOpenInPortraitWhileABookPlays(tester);
      await everyControlOfThePlayerIsOnThePanelWithItsSpokenLabel(tester);
      await everyControlStillIsAtPercentText(tester, 200);
    });
    testWidgets('''High contrast makes the panel solid''', (tester) async {
      await theSystemAsksForHighContrast(tester);
      await theTextTabIsOpenInPortraitWhileABookPlays(tester);
      await nothingOfTheTextShowsThroughThePanel(tester);
    });
  });
}
