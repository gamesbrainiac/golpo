// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/audio_plays_on_a_bluetooth_device_named.dart';
import './../../../steps/the_fullscreen_player_is_shown.dart';
import './../../../steps/the_output_control_shows_the_bluetooth_icon.dart';
import './../../../steps/a_screen_reader_is_on_and_audio_plays_on.dart';
import './../../../steps/focus_moves_to_the_output_control.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_mini_player_is_too_narrow_for_the_icon_beside_its_controls.dart';
import './../../../steps/it_is_shown.dart';
import './../../../steps/the_icon_is_omitted_and_playpause_stays_at_least_by_points.dart';
import './../../../steps/audio_plays_on_the_phone_speaker.dart';
import './../../../steps/wired_headphones_become_the_output.dart';
import './../../../steps/every_indicator_shows_the_headphones_icon.dart';

void main() {
  group('''Output indicator''', () {
    testWidgets('''Icon for the current kind''', (tester) async {
      await audioPlaysOnABluetoothDeviceNamed(tester, 'AirPods Pro');
      await theFullscreenPlayerIsShown(tester);
      await theOutputControlShowsTheBluetoothIcon(tester);
    }, tags: ['wip']);
    testWidgets('''Accessible label''', (tester) async {
      await aScreenReaderIsOnAndAudioPlaysOn(tester, 'AirPods Pro');
      await focusMovesToTheOutputControl(tester);
      await itReads(tester, 'Output: AirPods Pro, Bluetooth');
    }, tags: ['wip']);
    testWidgets('''Mini player space''', (tester) async {
      await theMiniPlayerIsTooNarrowForTheIconBesideItsControls(tester);
      await itIsShown(tester);
      await theIconIsOmittedAndPlaypauseStaysAtLeastByPoints(tester, 44, 44);
    }, tags: ['wip']);
    testWidgets('''Output changes''', (tester) async {
      await audioPlaysOnThePhoneSpeaker(tester);
      await wiredHeadphonesBecomeTheOutput(tester);
      await everyIndicatorShowsTheHeadphonesIcon(tester);
    }, tags: ['wip']);
  });
}
