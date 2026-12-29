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
import './../../../steps/a_library_longer_than_the_screen_with_a_book_loaded.dart';
import './../../../steps/the_user_scrolls_the_library_to_its_end.dart';
import './../../../steps/tiles_went_on_under_the_mini_player_and_the_last_one_ends_above_it.dart';
import './../../../steps/the_mini_player_is_visible.dart';
import './../../../steps/the_user_taps_it.dart';
import './../../../steps/the_fullscreen_player_opens.dart';
import './../../../steps/the_mini_player_is_visible_and_playing.dart';
import './../../../steps/the_user_taps_its_playpause_button.dart';
import './../../../steps/playback_pauses_and_the_fullscreen_player_does_not_open.dart';
import './../../../steps/a_phone_points_wide_at_text_with_a_book_loaded.dart';
import './../../../steps/the_mini_players_cover_and_playpause_button_are_points_and_every_control_is_inside_the_window.dart';
import './../../../steps/a_library_tile_can_be_tapped_above_the_mini_player.dart';

void main() {
  group('''Mini player''', () {
    testWidgets('''Mini player appears''', (tester) async {
      await noBookIsLoaded(tester);
      await theUserStartsABook(tester);
      await theMiniPlayerAppearsOnEveryTab(tester);
    });
    testWidgets('''Mini player in landscape''', (tester) async {
      await aPhoneInLandscapeWithABookLoaded(tester);
      await theLibraryTabIsShown(tester);
      await theMiniPlayerSitsAtTheBottomOfTheContentBesideTheRailAndDoesNotCoverTheRail(
        tester,
      );
    });
    testWidgets('''The library goes on under the mini player''', (
      tester,
    ) async {
      await aLibraryLongerThanTheScreenWithABookLoaded(tester);
      await theUserScrollsTheLibraryToItsEnd(tester);
      await tilesWentOnUnderTheMiniPlayerAndTheLastOneEndsAboveIt(tester);
    });
    testWidgets('''Open from the mini player''', (tester) async {
      await theMiniPlayerIsVisible(tester);
      await theUserTapsIt(tester);
      await theFullscreenPlayerOpens(tester);
    });
    testWidgets('''Toggle from the mini player''', (tester) async {
      await theMiniPlayerIsVisibleAndPlaying(tester);
      await theUserTapsItsPlaypauseButton(tester);
      await playbackPausesAndTheFullscreenPlayerDoesNotOpen(tester);
    });
    testWidgets('''Mini player with large text on a narrow phone''', (
      tester,
    ) async {
      await aPhonePointsWideAtTextWithABookLoaded(tester, 360, 200);
      await theLibraryTabIsShown(tester);
      await theMiniPlayersCoverAndPlaypauseButtonArePointsAndEveryControlIsInsideTheWindow(
        tester,
        54,
      );
      await aLibraryTileCanBeTappedAboveTheMiniPlayer(tester);
    });
  });
}
