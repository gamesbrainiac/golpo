// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_the_library_results_for.dart';
import './../../../steps/the_user_has_scrolled_the_results_by_points.dart';
import './../../../steps/the_section_of_arrives.dart';
import './../../../steps/the_items_already_on_screen_keep_their_position.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_search_tab_is_waiting_for.dart';
import './../../../steps/the_section_of_arrives_with_results.dart';
import './../../../steps/a_polite_announcement_reads.dart';
import './../../../steps/focus_does_not_move.dart';

void main() {
  group('''Incremental arrival per source screen''', () {
    testWidgets('''Late arrival does not move content''', (tester) async {
      await theSearchTabShowsTheLibraryResultsFor(tester, 'dracula');
      await theUserHasScrolledTheResultsByPoints(tester, 120);
      await theSectionOfArrives(tester, 'Mock Store');
      await theItemsAlreadyOnScreenKeepTheirPosition(tester);
    }, tags: ['wip']);
    testWidgets('''Arrival is announced politely''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSearchTabIsWaitingFor(tester, 'Mock Store');
      await theSectionOfArrivesWithResults(tester, 'Mock Store', 20);
      await aPoliteAnnouncementReads(tester, 'Mock Store, 20 results');
      await focusDoesNotMove(tester);
    }, tags: ['wip']);
  });
}
