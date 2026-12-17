// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_player_is_in_landscape.dart';
import './../../../steps/the_user_taps_the_output_control.dart';
import './../../../steps/the_picker_opens_without_covering_the_transport_controls_beyond_its_panel_and_playback_continues.dart';
import './../../../steps/eight_outputs_are_available_in_landscape.dart';
import './../../../steps/the_picker_is_open.dart';
import './../../../steps/the_list_scrolls_and_the_volume_control_stays_visible.dart';

void main() {
  group('''Landscape picker layout''', () {
    testWidgets('''Landscape picker''', (tester) async {
      await thePlayerIsInLandscape(tester);
      await theUserTapsTheOutputControl(tester);
      await thePickerOpensWithoutCoveringTheTransportControlsBeyondItsPanelAndPlaybackContinues(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Many outputs''', (tester) async {
      await eightOutputsAreAvailableInLandscape(tester);
      await thePickerIsOpen(tester);
      await theListScrollsAndTheVolumeControlStaysVisible(tester);
    }, tags: ['wip']);
  });
}
