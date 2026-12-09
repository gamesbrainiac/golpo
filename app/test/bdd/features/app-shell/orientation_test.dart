// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_device_has_a_display_cutout.dart';
import './../../../steps/the_app_is_running_on_the_tab_in.dart';
import './../../../steps/the_device_is_rotated_to.dart';
import './../../../steps/no_shell_content_or_control_is_obscured_by_the_cutout_or_the_system_gesture_area.dart';
import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/i_scroll_the_library_list.dart';
import './../../../steps/the_tab_is_shown.dart';
import './../../../steps/the_library_list_is_at_the_same_scroll_position.dart';

void main() {
  group('''Orientation and safe areas''', () {
    testWidgets('''Device with a notch''', (tester) async {
      await theDeviceHasADisplayCutout(tester);
      await theAppIsRunningOnTheTabIn(tester, 'Library', 'portrait');
      await theDeviceIsRotatedTo(tester, 'landscape');
      await noShellContentOrControlIsObscuredByTheCutoutOrTheSystemGestureArea(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Rotating to landscape''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await iScrollTheLibraryList(tester);
      await theDeviceIsRotatedTo(tester, 'landscape');
      await theTabIsShown(tester, 'Library');
      await theLibraryListIsAtTheSameScrollPosition(tester);
    }, tags: ['wip']);
  });
}
