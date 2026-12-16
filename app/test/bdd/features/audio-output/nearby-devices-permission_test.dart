// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/android_with_nearby_devices_not_allowed_and_the_picker_never_opened_before.dart';
import './../../../steps/the_user_opens_the_picker.dart';
import './../../../steps/a_oneline_reason_with_allow_and_not_now_is_shown_and_no_system_prompt_has_appeared_yet.dart';
import './../../../steps/the_nearby_devices_explanation_is_shown_and_bluetooth_headphones_are_playing.dart';
import './../../../steps/the_user_taps_allow_accepts_the_system_prompt_and_taps.dart';
import './../../../steps/the_bluetooth_device_is_listed_by_name_and_the_sound_moves_to_the_phone_speaker_without_opening_the_system_switcher.dart';
import './../../../steps/the_nearby_devices_explanation_is_shown.dart';
import './../../../steps/the_user_taps_not_now_and_opens_the_picker_again_later.dart';
import './../../../steps/the_picker_still_lists_the_outputs_a_row_tap_opens_the_system_output_switcher_and_the_explanation_is_not_shown_again.dart';
import './../../../steps/the_user_refused_the_nearby_devices_prompt_so_that_it_no_longer_appears.dart';
import './../../../steps/a_line_explains_it_can_be_allowed_in_the_system_settings_and_its_button_opens_them.dart';

void main() {
  group('''Nearby devices permission on Android''', () {
    testWidgets('''Explanation before the Nearby devices prompt''', (
      tester,
    ) async {
      await androidWithNearbyDevicesNotAllowedAndThePickerNeverOpenedBefore(
        tester,
      );
      await theUserOpensThePicker(tester);
      await aOnelineReasonWithAllowAndNotNowIsShownAndNoSystemPromptHasAppearedYet(
        tester,
      );
    });
    testWidgets('''Allowed Nearby devices moves playback directly''', (
      tester,
    ) async {
      await theNearbyDevicesExplanationIsShownAndBluetoothHeadphonesArePlaying(
        tester,
      );
      await theUserTapsAllowAcceptsTheSystemPromptAndTaps(tester, 'This phone');
      await theBluetoothDeviceIsListedByNameAndTheSoundMovesToThePhoneSpeakerWithoutOpeningTheSystemSwitcher(
        tester,
      );
    });
    testWidgets('''Declined Nearby devices keeps the system switcher''', (
      tester,
    ) async {
      await theNearbyDevicesExplanationIsShown(tester);
      await theUserTapsNotNowAndOpensThePickerAgainLater(tester);
      await thePickerStillListsTheOutputsARowTapOpensTheSystemOutputSwitcherAndTheExplanationIsNotShownAgain(
        tester,
      );
    });
    testWidgets('''Nearby devices declined for good''', (tester) async {
      await theUserRefusedTheNearbyDevicesPromptSoThatItNoLongerAppears(tester);
      await theUserOpensThePicker(tester);
      await aLineExplainsItCanBeAllowedInTheSystemSettingsAndItsButtonOpensThem(
        tester,
      );
    });
  });
}
