// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/no_book_is_loaded.dart';
import './../../../steps/the_user_starts_a_book.dart';
import './../../../steps/the_mini_player_appears_on_every_tab.dart';
import './../../../steps/a_phone_in_landscape_with_a_book_loaded.dart';
import './../../../steps/the_library_tab_is_shown.dart';
import './../../../steps/the_mini_player_sits_at_the_bottom_of_the_content_beside_the_rail_and_does_not_cover_the_rail.dart';
import './../../../steps/the_mini_player_is_visible.dart';
import './../../../steps/the_user_taps_it.dart';
import './../../../steps/the_fullscreen_player_opens.dart';
import './../../../steps/the_mini_player_is_visible_and_playing.dart';
import './../../../steps/the_user_taps_its_playpause_button.dart';
import './../../../steps/playback_pauses_and_the_fullscreen_player_does_not_open.dart';

void main() {
  group('''Mini player''', () {
    testWidgets('''Mini player appears''', (tester) async {
      await noBookIsLoaded(tester);
      await theUserStartsABook(tester);
      await theMiniPlayerAppearsOnEveryTab(tester);
    }, tags: ['wip']);
    testWidgets('''Mini player in landscape''', (tester) async {
      await aPhoneInLandscapeWithABookLoaded(tester);
      await theLibraryTabIsShown(tester);
      await theMiniPlayerSitsAtTheBottomOfTheContentBesideTheRailAndDoesNotCoverTheRail(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Open from the mini player''', (tester) async {
      await theMiniPlayerIsVisible(tester);
      await theUserTapsIt(tester);
      await theFullscreenPlayerOpens(tester);
    }, tags: ['wip']);
    testWidgets('''Toggle from the mini player''', (tester) async {
      await theMiniPlayerIsVisibleAndPlaying(tester);
      await theUserTapsItsPlaypauseButton(tester);
      await playbackPausesAndTheFullscreenPlayerDoesNotOpen(tester);
    }, tags: ['wip']);
  });
}
