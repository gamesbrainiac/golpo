// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['playback-background', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_process_was_killed.dart';
import './../../../steps/the_app_is_opened.dart';
import './../../../steps/the_mini_player_shows_the_last_book_at_its_saved_position_paused.dart';
import './../../../steps/the_last_played_book_was_deleted.dart';
import './../../../steps/the_app_restores_state.dart';
import './../../../steps/no_book_is_loaded_and_the_mini_player_is_hidden.dart';

void main() {
  group('''Restore on open''', () {
    testWidgets('''Reopen after kill''', (tester) async {
      await theProcessWasKilled(tester);
      await theAppIsOpened(tester);
      await theMiniPlayerShowsTheLastBookAtItsSavedPositionPaused(tester);
    }, tags: ['wip']);
    testWidgets('''Last book was deleted''', (tester) async {
      await theLastPlayedBookWasDeleted(tester);
      await theAppRestoresState(tester);
      await noBookIsLoadedAndTheMiniPlayerIsHidden(tester);
    }, tags: ['wip']);
  });
}
