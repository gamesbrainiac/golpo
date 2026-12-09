// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_fullscreen_player_is_open_and_playing.dart';
import './../../../steps/the_user_swipes_down.dart';
import './../../../steps/the_player_closes_and_audio_continues.dart';
import './../../../steps/a_file_error_occurs.dart';
import './../../../steps/the_player_is_open.dart';
import './../../../steps/an_inline_error_with_retry_and_skip_actions_replaces_the_play_button_state.dart';

void main() {
  group('''Dismissal and state''', () {
    testWidgets('''Swipe down''', (tester) async {
      await theFullscreenPlayerIsOpenAndPlaying(tester);
      await theUserSwipesDown(tester);
      await thePlayerClosesAndAudioContinues(tester);
    }, tags: ['wip']);
    testWidgets('''Error state in the player''', (tester) async {
      await aFileErrorOccurs(tester);
      await thePlayerIsOpen(tester);
      await anInlineErrorWithRetryAndSkipActionsReplacesThePlayButtonState(
        tester,
      );
    }, tags: ['wip']);
  });
}
