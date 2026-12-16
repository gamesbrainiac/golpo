// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/android_with_the_phone_airpods_and_a_cast_speaker_available.dart';
import './../../../steps/the_user_taps_the_output_control.dart';
import './../../../steps/lists_each_with_icon_name_and_kind_and_marks_the_current_one.dart';
import './../../../steps/ios_playing_on_airpods_with_a_cast_speaker_available.dart';
import './../../../steps/lists_airpods_as_current_and_a_button_that_opens_the_system_picker.dart';
import './../../../steps/android_and_the_picker_is_open.dart';
import './../../../steps/a_wired_headset_is_plugged_in.dart';
import './../../../steps/a_headphones_row_appears_without_reopening.dart';
import './../../../steps/ios_and_the_picker_is_open.dart';
import './../../../steps/wired_headphones_are_plugged_in.dart';
import './../../../steps/the_current_row_changes_to_headphones.dart';
import './../../../steps/the_picker_lists.dart';
import './../../../steps/the_speaker_goes_offline.dart';
import './../../../steps/its_row_is_removed_and_the_rest_stay.dart';
import './../../../steps/the_picker_is_open.dart';
import './../../../steps/the_user_moves_the_volume_control.dart';
import './../../../steps/the_volume_of_the_current_output_changes.dart';

void main() {
  group('''Play on picker''', () {
    testWidgets('''Open the picker on Android''', (tester) async {
      await androidWithThePhoneAirpodsAndACastSpeakerAvailable(
        tester,
        'Kitchen',
      );
      await theUserTapsTheOutputControl(tester);
      await listsEachWithIconNameAndKindAndMarksTheCurrentOne(
        tester,
        'Play on',
      );
    }, tags: ['wip']);
    testWidgets('''Open the picker on iOS''', (tester) async {
      await iosPlayingOnAirpodsWithACastSpeakerAvailable(tester, 'Kitchen');
      await theUserTapsTheOutputControl(tester);
      await listsAirpodsAsCurrentAndAButtonThatOpensTheSystemPicker(
        tester,
        'Play on',
        'This phone',
        'Kitchen',
      );
    }, tags: ['wip']);
    testWidgets('''Device appears on Android''', (tester) async {
      await androidAndThePickerIsOpen(tester);
      await aWiredHeadsetIsPluggedIn(tester);
      await aHeadphonesRowAppearsWithoutReopening(tester);
    }, tags: ['wip']);
    testWidgets('''Current route changes on iOS''', (tester) async {
      await iosAndThePickerIsOpen(tester);
      await wiredHeadphonesArePluggedIn(tester);
      await theCurrentRowChangesToHeadphones(tester);
    }, tags: ['wip']);
    testWidgets('''Device disappears''', (tester) async {
      await thePickerLists(tester, 'Kitchen');
      await theSpeakerGoesOffline(tester);
      await itsRowIsRemovedAndTheRestStay(tester);
    }, tags: ['wip']);
    testWidgets('''Volume in the picker''', (tester) async {
      await thePickerIsOpen(tester);
      await theUserMovesTheVolumeControl(tester);
      await theVolumeOfTheCurrentOutputChanges(tester);
    }, tags: ['wip']);
  });
}
