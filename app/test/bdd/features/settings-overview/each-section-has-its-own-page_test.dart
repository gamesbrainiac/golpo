// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_scrolls_down_opens_backup_and_goes_back.dart';
import './../../../steps/the_overview_stands_where_it_was.dart';
import './../../../steps/the_listener_taps_in_the_recap_tab.dart';
import './../../../steps/the_ai_summaries_page_is_open_and_going_back_from_there_does_not_skip_the_overview.dart';

void main() {
  group('''Each section has its own page''', () {
    testWidgets('''Open a section and go back''', (tester) async {
      await theListenerScrollsDownOpensBackupAndGoesBack(tester);
      await theOverviewStandsWhereItWas(tester);
    }, tags: ['wip']);
    testWidgets('''A link opens the section's page''', (tester) async {
      await theListenerTapsInTheRecapTab(tester, 'Open AI summaries');
      await theAiSummariesPageIsOpenAndGoingBackFromThereDoesNotSkipTheOverview(
        tester,
      );
    }, tags: ['wip']);
  });
}
