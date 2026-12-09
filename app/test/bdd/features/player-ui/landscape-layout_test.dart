// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_fullscreen_player_is_open_in_portrait.dart';
import './../../../steps/the_device_is_rotated_to.dart';
import './../../../steps/the_cover_sits_on_the_left_the_controls_on_the_right_and_playback_is_not_interrupted.dart';

void main() {
  group('''Landscape layout''', () {
    testWidgets('''Rotate to landscape''', (tester) async {
      await theFullscreenPlayerIsOpenInPortrait(tester);
      await theDeviceIsRotatedTo(tester, 'landscape');
      await theCoverSitsOnTheLeftTheControlsOnTheRightAndPlaybackIsNotInterrupted(
        tester,
      );
    }, tags: ['wip']);
  });
}
