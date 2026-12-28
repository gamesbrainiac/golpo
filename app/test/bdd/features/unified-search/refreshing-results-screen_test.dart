// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_results_from.dart';
import './../../../steps/the_user_pulls_the_results_down.dart';
import './../../../steps/was_asked_times.dart';
import './../../../steps/a_screen_reader_user_presses_the_button.dart';
import './../../../steps/a_keyboard_user_presses_f5_in_the_search_field.dart';

void main() {
  group('''Refreshing results screen''', () {
    testWidgets('''Pulling the results down refreshes''', (tester) async {
      await theSearchTabShowsResultsFrom(tester, 20, 'Mock Store');
      await theUserPullsTheResultsDown(tester);
      await wasAskedTimes(tester, 'Mock Store', 2);
    });
    testWidgets('''Refresh without a gesture''', (tester) async {
      await theSearchTabShowsResultsFrom(tester, 20, 'Mock Store');
      await aScreenReaderUserPressesTheButton(tester, 'Refresh results');
      await wasAskedTimes(tester, 'Mock Store', 2);
      await aKeyboardUserPressesF5InTheSearchField(tester);
      await wasAskedTimes(tester, 'Mock Store', 3);
    });
  });
}
