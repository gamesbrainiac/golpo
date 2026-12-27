// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_iphone_with_the_search_tab_open.dart';
import './../../../steps/the_user_taps_the_search_field_and_the_keyboard_comes_up.dart';
import './../../../steps/the_navigation_bar_is_hidden.dart';
import './../../../steps/the_user_taps_the_empty_area_below_the_search_field.dart';
import './../../../steps/the_keyboard_is_closed_and_the_navigation_bar_is_shown.dart';
import './../../../steps/i_tap_the_destination.dart';
import './../../../steps/the_screen_is_shown.dart';
import './../../../steps/an_iphone_with_results_for_and_the_keyboard_up.dart';
import './../../../steps/the_user_drags_the_results.dart';
import './../../../steps/the_query_and_its_results_are_still_shown.dart';
import './../../../steps/the_user_taps_the_first_result_once.dart';
import './../../../steps/that_result_is_opened.dart';
import './../../../steps/a_screen_reader_user_activates.dart';
import './../../../steps/an_android_phone_with_the_search_tab_open.dart';
import './../../../steps/the_keyboard_is_still_up.dart';
import './../../../steps/no_control_to_close_the_keyboard_is_shown.dart';

void main() {
  group('''Leaving the keyboard on iPhone and iPad''', () {
    testWidgets(
      '''A touch outside the field brings the navigation bar back''',
      (tester) async {
        await anIphoneWithTheSearchTabOpen(tester);
        await theUserTapsTheSearchFieldAndTheKeyboardComesUp(tester);
        await theNavigationBarIsHidden(tester);
        await theUserTapsTheEmptyAreaBelowTheSearchField(tester);
        await theKeyboardIsClosedAndTheNavigationBarIsShown(tester);
        await iTapTheDestination(tester, 'Library');
        await theScreenIsShown(tester, 'Library');
      },
    );
    testWidgets('''Dragging the results closes the keyboard''', (tester) async {
      await anIphoneWithResultsForAndTheKeyboardUp(tester, 'dracula');
      await theUserDragsTheResults(tester);
      await theKeyboardIsClosedAndTheNavigationBarIsShown(tester);
      await theQueryAndItsResultsAreStillShown(tester, 'dracula');
    });
    testWidgets(
      '''The touch that closes the keyboard still opens the result''',
      (tester) async {
        await anIphoneWithResultsForAndTheKeyboardUp(tester, 'dracula');
        await theUserTapsTheFirstResultOnce(tester);
        await theKeyboardIsClosedAndTheNavigationBarIsShown(tester);
        await thatResultIsOpened(tester);
      },
    );
    testWidgets('''Done closes the keyboard''', (tester) async {
      await anIphoneWithResultsForAndTheKeyboardUp(tester, 'dracula');
      await aScreenReaderUserActivates(tester, 'Done, close the keyboard');
      await theKeyboardIsClosedAndTheNavigationBarIsShown(tester);
      await theQueryAndItsResultsAreStillShown(tester, 'dracula');
    });
    testWidgets('''Android keeps its own way''', (tester) async {
      await anAndroidPhoneWithTheSearchTabOpen(tester);
      await theUserTapsTheSearchFieldAndTheKeyboardComesUp(tester);
      await theUserTapsTheEmptyAreaBelowTheSearchField(tester);
      await theKeyboardIsStillUp(tester);
      await noControlToCloseTheKeyboardIsShown(tester);
    });
  });
}
