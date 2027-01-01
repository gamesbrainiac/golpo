// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_window_is_wide_and_the_listener_taps_plugins.dart';
import './../../../steps/the_plugins_page_shows_beside_the_list_and_its_row_is_marked_as_selected.dart';
import './../../../steps/the_downloads_page_is_open_beside_the_list_and_the_window_becomes_narrow.dart';
import './../../../steps/the_downloads_page_is_open_alone_and_going_back_shows_the_overview.dart';

void main() {
  group('''Overview and page side by side''', () {
    testWidgets('''A tap changes the page beside the list''', (tester) async {
      await theWindowIsWideAndTheListenerTapsPlugins(tester);
      await thePluginsPageShowsBesideTheListAndItsRowIsMarkedAsSelected(tester);
    }, tags: ['wip']);
    testWidgets('''Turning the device keeps the page''', (tester) async {
      await theDownloadsPageIsOpenBesideTheListAndTheWindowBecomesNarrow(
        tester,
      );
      await theDownloadsPageIsOpenAloneAndGoingBackShowsTheOverview(tester);
    }, tags: ['wip']);
  });
}
