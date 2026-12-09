// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/the_device_is_rotated_to.dart';
import './../../../steps/the_destinations_library_search_downloads_and_settings_appear_in_a_rail_on_the_leading_edge.dart';
import './../../../steps/the_bottom_bar_is_not_shown.dart';
import './../../../steps/a_screen_reader_user_moves_focus_across_the_rail.dart';
import './../../../steps/each_destination_is_announced_with_its_name_its_role_and_whether_it_is_selected.dart';
import './../../../steps/each_destination_target_is_at_least_by_points.dart';

void main() {
  group('''Landscape navigation''', () {
    testWidgets('''Navigation rail in landscape''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await theDeviceIsRotatedTo(tester, 'landscape');
      await theDestinationsLibrarySearchDownloadsAndSettingsAppearInARailOnTheLeadingEdge(
        tester,
      );
      await theBottomBarIsNotShown(tester);
    }, tags: ['wip']);
    testWidgets('''Rail accessibility''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await theDeviceIsRotatedTo(tester, 'landscape');
      await aScreenReaderUserMovesFocusAcrossTheRail(tester);
      await eachDestinationIsAnnouncedWithItsNameItsRoleAndWhetherItIsSelected(
        tester,
      );
      await eachDestinationTargetIsAtLeastByPoints(tester, 44, 44);
    }, tags: ['wip']);
  });
}
