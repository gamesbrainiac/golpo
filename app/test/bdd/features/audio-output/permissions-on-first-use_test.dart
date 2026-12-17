// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_fresh_install.dart';
import './../../../steps/the_app_is_used_for_local_playback_only.dart';
import './../../../steps/no_local_network_or_nearby_devices_prompt_appears.dart';
import './../../../steps/the_permission_was_never_requested.dart';
import './../../../steps/the_user_first_opens_the_picker.dart';
import './../../../steps/an_explanation_is_shown_before_the_system_prompt.dart';
import './../../../steps/the_user_denied_the_permission.dart';
import './../../../steps/the_picker_opens.dart';
import './../../../steps/phone_wired_and_bluetooth_outputs_work_and_a_row_explains_how_to_allow_cast_devices_in_settings.dart';

void main() {
  group('''Permissions on first use''', () {
    testWidgets('''No prompt at launch''', (tester) async {
      await aFreshInstall(tester);
      await theAppIsUsedForLocalPlaybackOnly(tester);
      await noLocalNetworkOrNearbyDevicesPromptAppears(tester);
    }, tags: ['wip']);
    testWidgets('''Explanation first''', (tester) async {
      await thePermissionWasNeverRequested(tester);
      await theUserFirstOpensThePicker(tester);
      await anExplanationIsShownBeforeTheSystemPrompt(tester);
    }, tags: ['wip']);
    testWidgets('''Permission denied''', (tester) async {
      await theUserDeniedThePermission(tester);
      await thePickerOpens(tester);
      await phoneWiredAndBluetoothOutputsWorkAndARowExplainsHowToAllowCastDevicesInSettings(
        tester,
      );
    }, tags: ['wip']);
  });
}
