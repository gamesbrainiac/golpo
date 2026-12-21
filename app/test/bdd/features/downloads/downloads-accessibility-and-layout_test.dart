// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_downloads_tab_shows_at_percent_with_minutes_left.dart';
import './../../../steps/a_screen_reader_focuses_the_active_row.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_downloads_tab_shows_at_percent.dart';
import './../../../steps/progress_passes_from_percent_to_percent.dart';
import './../../../steps/exactly_one_announcement_is_made.dart';
import './../../../steps/the_text_scale_is_percent.dart';
import './../../../steps/the_downloads_tab_shows_downloading.dart';
import './../../../steps/the_downloads_tab_is_displayed.dart';
import './../../../steps/rows_wrap_without_clipping.dart';
import './../../../steps/the_pause_control_stays_reachable.dart';
import './../../../steps/the_downloads_tab_shows_needing_attention.dart';
import './../../../steps/the_entry_is_marked_with_an_icon_and_text_not_colour_alone.dart';

void main() {
  group('''Downloads accessibility and layout''', () {
    testWidgets('''Row sentence''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsAtPercentWithMinutesLeft(
        tester,
        'Dracula',
        42,
        12,
      );
      await aScreenReaderFocusesTheActiveRow(tester);
      await itReads(
        tester,
        'Dracula, downloading, 42 percent, 12 minutes left',
      );
    }, tags: ['wip']);
    testWidgets('''Progress is not noisy''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsAtPercent(tester, 'Dracula', 24);
      await progressPassesFromPercentToPercent(tester, 24, 26);
      await exactlyOneAnnouncementIsMade(tester, 'Dracula, 25 percent');
    }, tags: ['wip']);
    testWidgets('''Large text''', (tester) async {
      await theTextScaleIsPercent(tester, 200);
      await theDownloadsTabShowsDownloading(tester, 'Dracula');
      await theDownloadsTabIsDisplayed(tester);
      await rowsWrapWithoutClipping(tester);
      await thePauseControlStaysReachable(tester);
    }, tags: ['wip']);
    testWidgets('''Progress not colour only''', (tester) async {
      await theDownloadsTabShowsNeedingAttention(tester, 'Dracula');
      await theDownloadsTabIsDisplayed(tester);
      await theEntryIsMarkedWithAnIconAndTextNotColourAlone(tester);
    }, tags: ['wip']);
  });
}
