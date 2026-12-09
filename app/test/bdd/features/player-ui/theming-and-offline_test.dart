// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_light_theme_is_active.dart';
import './../../../steps/the_player_is_opened.dart';
import './../../../steps/text_and_controls_meet_a_contrast_ratio_of_at_least_to.dart';
import './../../../steps/the_device_is_offline.dart';
import './../../../steps/a_stored_book_is_played.dart';
import './../../../steps/playback_and_all_player_controls_work.dart';

void main() {
  group('''Theming and offline state''', () {
    testWidgets('''Light theme''', (tester) async {
      await theLightThemeIsActive(tester);
      await thePlayerIsOpened(tester);
      await textAndControlsMeetAContrastRatioOfAtLeastTo(tester, 4.5, 1);
    }, tags: ['wip']);
    testWidgets('''Airplane mode''', (tester) async {
      await theDeviceIsOffline(tester);
      await aStoredBookIsPlayed(tester);
      await playbackAndAllPlayerControlsWork(tester);
    }, tags: ['wip']);
  });
}
