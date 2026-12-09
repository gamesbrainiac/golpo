// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_sets_skip_forward_to_seconds_and_restarts_the_app.dart';
import './../../../steps/the_setting_shows_and_the_players_forward_button_shows.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_autoplay_switch_is_focused.dart';
import './../../../steps/it_reads.dart';

void main() {
  group('''Playback settings''', () {
    testWidgets('''Change the forward interval''', (tester) async {
      await theUserSetsSkipForwardToSecondsAndRestartsTheApp(tester, 45);
      await theSettingShowsAndThePlayersForwardButtonShows(tester, 45, 45);
    }, tags: ['wip']);
    testWidgets('''Settings are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theAutoplaySwitchIsFocused(tester);
      await itReads(tester, 'Auto-play next book, on');
    }, tags: ['wip']);
  });
}
