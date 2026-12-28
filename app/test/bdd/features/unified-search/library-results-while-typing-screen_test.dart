// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_holds_and_the_search_tab_is_open_with.dart';
import './../../../steps/the_user_types_and_stops_for_ms.dart';
import './../../../steps/the_section_shows.dart';
import './../../../steps/the_line_is_shown_with.dart';
import './../../../steps/was_asked_times.dart';
import './../../../steps/the_library_result_is_still_in_the_same_place_when_has_answered.dart';
import './../../../steps/the_user_activates.dart';
import './../../../steps/the_search_tab_is_open_and_no_plugin_is_enabled_for_search.dart';
import './../../../steps/no_line_about_waiting_plugins_is_shown.dart';

void main() {
  group('''Library results while typing screen''', () {
    testWidgets('''Library answers while plugins wait''', (tester) async {
      await theLibraryHoldsAndTheSearchTabIsOpenWith(
        tester,
        'Dracula',
        'Mock Store',
      );
      await theUserTypesAndStopsForMs(tester, 'dracula', 1000);
      await theSectionShows(tester, 'In your library', 'Dracula');
      await theLineIsShownWith(
        tester,
        'Plugins are searched when you stop typing',
        'Search now',
      );
      await wasAskedTimes(tester, 'Mock Store', 0);
    });
    testWidgets('''Library results stay in place when plugins answer''', (
      tester,
    ) async {
      await theLibraryHoldsAndTheSearchTabIsOpenWith(
        tester,
        'Dracula',
        'Mock Store',
      );
      await theUserTypesAndStopsForMs(tester, 'dracula', 1000);
      await theLibraryResultIsStillInTheSamePlaceWhenHasAnswered(
        tester,
        'Dracula',
        'Mock Store',
      );
    });
    testWidgets('''The line of a short query says what to do''', (
      tester,
    ) async {
      await theLibraryHoldsAndTheSearchTabIsOpenWith(
        tester,
        'It',
        'Mock Store',
      );
      await theUserTypesAndStopsForMs(tester, 'It', 9000);
      await theLineIsShownWith(
        tester,
        'Plugins are searched by themselves from 3 letters on',
        'Search now',
      );
      await wasAskedTimes(tester, 'Mock Store', 0);
      await theUserActivates(tester, 'Search now');
      await wasAskedTimes(tester, 'Mock Store', 1);
    });
    testWidgets('''No line without a plugin that can search''', (tester) async {
      await theSearchTabIsOpenAndNoPluginIsEnabledForSearch(tester);
      await theUserTypesAndStopsForMs(tester, 'dracula', 1000);
      await noLineAboutWaitingPluginsIsShown(tester);
    });
  });
}
