// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_results_from_the_library_and_from.dart';
import './../../../steps/the_user_selects_the_chip.dart';
import './../../../steps/only_the_section_of_is_shown.dart';
import './../../../steps/the_search_tab_shows_in_an_error_state.dart';
import './../../../steps/the_chip_shows_a_warning_mark.dart';
import './../../../steps/its_label_reads.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_phone_points_wide_at_text_scale.dart';
import './../../../steps/the_search_tab_shows_the_chip_row.dart';
import './../../../steps/every_chip_has_a_target_of_at_least_points.dart';
import './../../../steps/no_chip_is_clipped.dart';
import './../../../steps/the_selected_chip_is_announced_as_selected.dart';
import './../../../steps/the_search_tab_shows_results_with_the_chip_selected.dart';
import './../../../steps/the_user_changes_the_query_text_to.dart';
import './../../../steps/the_chip_is_selected.dart';

void main() {
  group('''Source filter chips''', () {
    testWidgets('''Filter to one source''', (tester) async {
      await theSearchTabShowsResultsFromTheLibraryAndFrom(tester, 'Mock Store');
      await theUserSelectsTheChip(tester, 'Mock Store');
      await onlyTheSectionOfIsShown(tester, 'Mock Store');
    }, tags: ['wip']);
    testWidgets('''Chip shows source problems''', (tester) async {
      await theSearchTabShowsInAnErrorState(tester, 'Mock Store');
      await theChipShowsAWarningMark(tester, 'Mock Store');
      await itsLabelReads(tester, 'Mock Store, problem');
    }, tags: ['wip']);
    testWidgets('''Chips are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aPhonePointsWideAtTextScale(tester, 320, 200);
      await theSearchTabShowsTheChipRow(tester);
      await everyChipHasATargetOfAtLeastPoints(tester, 44);
      await noChipIsClipped(tester);
      await theSelectedChipIsAnnouncedAsSelected(tester);
    }, tags: ['wip']);
    testWidgets('''Selection resets on new query''', (tester) async {
      await theSearchTabShowsResultsWithTheChipSelected(tester, 'Mock Store');
      await theUserChangesTheQueryTextTo(tester, 'stoker');
      await theChipIsSelected(tester, 'All');
    }, tags: ['wip']);
  });
}
