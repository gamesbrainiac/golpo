// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_declares_only_the_cover_domain.dart';
import './../../../steps/the_search_tab_shows_the_result_with_the_coverurl.dart';
import './../../../steps/the_row_of_shows_the_placeholder.dart';
import './../../../steps/no_request_is_made_to.dart';
import './../../../steps/the_search_tab_shows_the_result_with_no_narrator_and_no_duration.dart';
import './../../../steps/the_row_of_shows_no_narrator_and_no_duration.dart';
import './../../../steps/the_row_leaves_no_gap.dart';
import './../../../steps/the_cover_request_of_the_result_exceeds_mb.dart';
import './../../../steps/the_row_of_can_still_be_tapped.dart';
import './../../../steps/the_search_tab_shows_a_result_with_a_long_title.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/the_title_wraps_up_to_lines.dart';
import './../../../steps/nothing_overlaps.dart';
import './../../../steps/the_row_target_is_at_least_points_tall.dart';

void main() {
  group('''Result rows and covers''', () {
    testWidgets('''Off-allowlist cover falls back''', (tester) async {
      await thePluginDeclaresOnlyTheCoverDomain(
        tester,
        'Mock Store',
        'covers.example.org',
      );
      await theSearchTabShowsTheResultWithTheCoverurl(
        tester,
        'Dracula',
        'https://other.example.net/c.jpg',
      );
      await theRowOfShowsThePlaceholder(tester, 'Dracula');
      await noRequestIsMadeTo(tester, 'other.example.net');
    }, tags: ['wip']);
    testWidgets('''Missing optional fields''', (tester) async {
      await theSearchTabShowsTheResultWithNoNarratorAndNoDuration(
        tester,
        'Dracula',
      );
      await theRowOfShowsNoNarratorAndNoDuration(tester, 'Dracula');
      await theRowLeavesNoGap(tester);
    }, tags: ['wip']);
    testWidgets('''Cover loading failure''', (tester) async {
      await theCoverRequestOfTheResultExceedsMb(tester, 'Dracula', 2);
      await theRowOfShowsThePlaceholder(tester, 'Dracula');
      await theRowOfCanStillBeTapped(tester, 'Dracula');
    }, tags: ['wip']);
    testWidgets('''Rows scale with text''', (tester) async {
      await theSearchTabShowsAResultWithALongTitle(tester);
      await theSystemTextScaleIs(tester, 200);
      await theTitleWrapsUpToLines(tester, 3);
      await nothingOverlaps(tester);
      await theRowTargetIsAtLeastPointsTall(tester, 44);
    }, tags: ['wip']);
  });
}
