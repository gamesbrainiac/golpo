// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_launched_for_the_first_time.dart';
import './../../../steps/the_tab_is_shown.dart';
import './../../../steps/the_empty_state_is_shown.dart';
import './../../../steps/the_app_is_cold_started_in_profile_mode_on_the_reference_device.dart';
import './../../../steps/the_first_interactive_frame_is_rendered_in_under_seconds.dart';

void main() {
  group('''Launch to the library''', () {
    testWidgets('''First launch''', (tester) async {
      await theAppIsLaunchedForTheFirstTime(tester);
      await theTabIsShown(tester, 'Library');
      await theEmptyStateIsShown(tester, 'Library');
    }, tags: ['wip']);
    testWidgets('''Cold start budget''', (tester) async {
      await theAppIsColdStartedInProfileModeOnTheReferenceDevice(tester);
      await theFirstInteractiveFrameIsRenderedInUnderSeconds(tester, 2);
    }, tags: ['wip']);
  });
}
