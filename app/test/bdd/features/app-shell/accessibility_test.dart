// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/a_screen_reader_user_moves_focus_across_the_navigation_bar.dart';
import './../../../steps/each_destination_is_announced_with_its_name_its_role_and_whether_it_is_selected.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/no_shell_text_is_clipped_or_overlaps.dart';
import './../../../steps/all_destinations_remain_reachable.dart';

void main() {
  group('''Accessibility baseline''', () {
    testWidgets('''Screen reader navigation''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await aScreenReaderUserMovesFocusAcrossTheNavigationBar(tester);
      await eachDestinationIsAnnouncedWithItsNameItsRoleAndWhetherItIsSelected(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Large text''', (tester) async {
      await theSystemTextScaleIs(tester, 200);
      await theAppIsRunningOnTheTab(tester, 'Library');
      await noShellTextIsClippedOrOverlaps(tester);
      await allDestinationsRemainReachable(tester);
    }, tags: ['wip']);
  });
}
