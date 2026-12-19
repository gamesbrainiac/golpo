// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_results_from.dart';
import './../../../steps/the_section_header_shows.dart';
import './../../../steps/its_note_reads.dart';
import './../../../steps/the_search_tab_shows_finished_with_no_results.dart';
import './../../../steps/the_section_of_shows.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_search_tab_shows_results_in_and_results_from.dart';
import './../../../steps/a_screen_reader_user_moves_by_heading.dart';
import './../../../steps/the_headings_read_and.dart';

void main() {
  group('''Results grouped by source screen''', () {
    testWidgets('''Section header names the source''', (tester) async {
      await theSearchTabShowsResultsFrom(tester, 20, 'Mock Store');
      await theSectionHeaderShows(tester, 'Mock Store');
      await itsNoteReads(tester, 'Mock Store, 20 results');
    }, tags: ['wip']);
    testWidgets('''Empty section is explained''', (tester) async {
      await theSearchTabShowsFinishedWithNoResults(tester, 'Mock Store');
      await theSectionOfShows(tester, 'Mock Store', 'No matches');
    }, tags: ['wip']);
    testWidgets('''Section headers are navigable''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSearchTabShowsResultsInAndResultsFrom(
        tester,
        2,
        'In your library',
        20,
        'Mock Store',
      );
      await aScreenReaderUserMovesByHeading(tester);
      await theHeadingsReadAnd(
        tester,
        'In your library, 2 results',
        'Mock Store, 20 results',
      );
    }, tags: ['wip']);
  });
}
