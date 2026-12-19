// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/every_source_finished_with_no_results_for.dart';
import './../../../steps/the_screen_shows.dart';
import './../../../steps/the_suggestions_and_are_shown.dart';
import './../../../steps/the_search_field_holds_with_a_search_in_flight.dart';
import './../../../steps/the_user_activates.dart';
import './../../../steps/the_search_field_is_empty.dart';
import './../../../steps/the_inflight_queries_are_cancelled.dart';
import './../../../steps/the_recent_searches_are_shown.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_search_field.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_search_field_and_the_clear_button_have_targets_of_at_least_points.dart';
import './../../../steps/a_phone_points_wide_at_text_scale.dart';
import './../../../steps/the_onscreen_keyboard_is_visible.dart';
import './../../../steps/the_search_field_and_the_first_result_remain_visible.dart';
import './../../../steps/the_results_can_be_scrolled.dart';

void main() {
  group('''Search screen accessibility and states''', () {
    testWidgets('''No results anywhere''', (tester) async {
      await everySourceFinishedWithNoResultsFor(tester, 'dracula');
      await theScreenShows(tester, 'No results for dracula');
      await theSuggestionsAndAreShown(
        tester,
        'Check the spelling',
        'Add a plugin',
      );
    }, tags: ['wip']);
    testWidgets('''Clear control''', (tester) async {
      await theSearchFieldHoldsWithASearchInFlight(tester, 'dracula');
      await theUserActivates(tester, 'Clear search');
      await theSearchFieldIsEmpty(tester);
      await theInflightQueriesAreCancelled(tester);
      await theRecentSearchesAreShown(tester);
    }, tags: ['wip']);
    testWidgets('''Field labelled and sized''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aScreenReaderFocusesTheSearchField(tester);
      await itReads(tester, 'Search books');
      await theSearchFieldAndTheClearButtonHaveTargetsOfAtLeastPoints(
        tester,
        44,
      );
    }, tags: ['wip']);
    testWidgets('''Keyboard does not hide results''', (tester) async {
      await aPhonePointsWideAtTextScale(tester, 320, 200);
      await theOnscreenKeyboardIsVisible(tester);
      await theSearchFieldAndTheFirstResultRemainVisible(tester);
      await theResultsCanBeScrolled(tester);
    }, tags: ['wip']);
  });
}
