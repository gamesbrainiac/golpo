// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_the_recent_search.dart';
import './../../../steps/the_user_taps_the_recent_search.dart';
import './../../../steps/the_search_field_shows.dart';
import './../../../steps/every_source_is_queried_at_once.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_recent_search.dart';
import './../../../steps/it_reads_with_the_actions_and.dart';
import './../../../steps/each_action_has_a_target_of_at_least_points.dart';

void main() {
  group('''Recent searches screen''', () {
    testWidgets('''Recent query reruns''', (tester) async {
      await theSearchTabShowsTheRecentSearch(tester, 'dracula');
      await theUserTapsTheRecentSearch(tester, 'dracula');
      await theSearchFieldShows(tester, 'dracula');
      await everySourceIsQueriedAtOnce(tester);
    }, tags: ['wip']);
    testWidgets('''Recent entries are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSearchTabShowsTheRecentSearch(tester, 'dracula');
      await aScreenReaderFocusesTheRecentSearch(tester, 'dracula');
      await itReadsWithTheActionsAnd(
        tester,
        'Recent search dracula',
        'Search again',
        'Remove',
      );
      await eachActionHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
