// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_result_is_announced_once_and_the_focus_stays_where_it_was.dart';
import './../../../steps/a_width_of_points_and_percent_text_size.dart';
import './../../../steps/each_state_of_the_text_tab_and_the_switch_is_shown.dart';
import './../../../steps/every_word_can_be_read_and_every_action_can_be_reached.dart';

void main() {
  group('''Listening is accessible''', () {
    testWidgets('''Screen reader hears the result''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aPauseFindsThePlace(tester);
      await theResultIsAnnouncedOnceAndTheFocusStaysWhereItWas(tester);
    });
    testWidgets('''Large text on a small phone''', (tester) async {
      await aWidthOfPointsAndPercentTextSize(tester, 320, 200);
      await eachStateOfTheTextTabAndTheSwitchIsShown(tester);
      await everyWordCanBeReadAndEveryActionCanBeReached(tester);
    });
  });
}
