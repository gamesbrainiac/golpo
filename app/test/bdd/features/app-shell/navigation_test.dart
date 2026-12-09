// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/i_tap_the_destination.dart';
import './../../../steps/the_screen_is_shown.dart';
import './../../../steps/the_destination_is_marked_selected.dart';
import './../../../steps/i_scroll_the_library_list.dart';
import './../../../steps/the_library_list_is_at_the_same_scroll_position.dart';
import './../../../steps/i_press_system_back.dart';
import './../../../steps/the_tab_is_shown.dart';
import './../../../steps/the_app_is_left.dart';

void main() {
  group('''Primary navigation''', () {
    testWidgets('''Switching tabs''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await iTapTheDestination(tester, 'Search');
      await theScreenIsShown(tester, 'Search');
      await theDestinationIsMarkedSelected(tester, 'Search');
    }, tags: ['wip']);
    testWidgets('''Tab state is kept''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await iScrollTheLibraryList(tester);
      await iTapTheDestination(tester, 'Settings');
      await iTapTheDestination(tester, 'Library');
      await theLibraryListIsAtTheSameScrollPosition(tester);
    }, tags: ['wip']);
    testWidgets('''Android back from a non-default tab''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Downloads');
      await iPressSystemBack(tester);
      await theTabIsShown(tester, 'Library');
      await iPressSystemBack(tester);
      await theAppIsLeft(tester);
    }, tags: ['wip']);
  });
}
