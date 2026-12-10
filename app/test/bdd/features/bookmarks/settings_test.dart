// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['bookmarks', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_turns_off_automatic_bookmarks_on_play_and_restarts_the_app.dart';
import './../../../steps/the_switch_is_still_off_and_starting_playback_creates_no_bookmark.dart';

void main() {
  group('''Automatic bookmark settings''', () {
    testWidgets('''Turn off on play''', (tester) async {
      await theUserTurnsOffAutomaticBookmarksOnPlayAndRestartsTheApp(tester);
      await theSwitchIsStillOffAndStartingPlaybackCreatesNoBookmark(tester);
    }, tags: ['wip']);
  });
}
