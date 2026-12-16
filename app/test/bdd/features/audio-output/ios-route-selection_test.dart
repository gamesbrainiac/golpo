// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_runs_on_ios.dart';
import './../../../steps/the_user_chooses_to_change_to_a_bluetooth_or_airplay_output.dart';
import './../../../steps/the_system_route_picker_is_presented_and_golpo_shows_no_row_of_its_own_for_them.dart';
import './../../../steps/the_app_runs_on_ios_and_a_cast_speaker_is_found.dart';
import './../../../steps/the_picker_is_open.dart';
import './../../../steps/golpo_lists_the_cast_speaker_as_its_own_row.dart';

void main() {
  group('''Route selection on iOS''', () {
    testWidgets('''iOS Bluetooth''', (tester) async {
      await theAppRunsOnIos(tester);
      await theUserChoosesToChangeToABluetoothOrAirplayOutput(tester);
      await theSystemRoutePickerIsPresentedAndGolpoShowsNoRowOfItsOwnForThem(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''iOS Cast row''', (tester) async {
      await theAppRunsOnIosAndACastSpeakerIsFound(tester);
      await thePickerIsOpen(tester);
      await golpoListsTheCastSpeakerAsItsOwnRow(tester);
    }, tags: ['wip']);
  });
}
