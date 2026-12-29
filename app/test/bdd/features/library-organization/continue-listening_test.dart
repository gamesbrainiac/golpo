// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_last_played_book_is_at_progress.dart';
import './../../../steps/the_library_is_opened.dart';
import './../../../steps/the_highlighted_tile_shows_the_cover_of.dart';
import './../../../steps/the_highlighted_tile_shows_the_text.dart';
import './../../../steps/the_library_holds_and_was_played_last.dart';
import './../../../steps/the_tiles_are_in_this_order.dart';
import './../../../steps/only_is_highlighted.dart';
import './../../../steps/the_folder_holds_and_was_played_last.dart';
import './../../../steps/the_user_opens_the_folder.dart';
import './../../../steps/the_user_types_into_the_search_field.dart';
import './../../../steps/the_user_starts_selection_mode_with.dart';
import './../../../steps/the_user_drags_the_tile_of_into_the_gap_before_the_tile_of.dart';
import './../../../steps/the_stored_order_is.dart';
import './../../../steps/the_mini_player_is_visible_and_playing.dart';
import './../../../steps/the_highlighted_tile_shows_the_sound_symbol.dart';
import './../../../steps/the_user_taps_its_playpause_button.dart';
import './../../../steps/the_highlighted_tile_shows_no_sound_symbol.dart';
import './../../../steps/the_library_has_the_book_at_progress.dart';
import './../../../steps/no_tile_is_highlighted.dart';
import './../../../steps/the_last_played_book_is_and_the_book_was_played_before_it.dart';
import './../../../steps/the_book_is_deleted.dart';
import './../../../steps/the_user_taps_the_highlighted_tile.dart';
import './../../../steps/the_player_is_asked_to_play_from_its_saved_position.dart';
import './../../../steps/the_player_opens.dart';
import './../../../steps/a_screen_reader_focuses_the_highlighted_tile.dart';
import './../../../steps/it_is_announced_as.dart';
import './../../../steps/the_highlighted_tile_is_at_least_points_high_and_wide.dart';

void main() {
  group('''Highlighted book''', () {
    testWidgets('''Highlighted tile shows the last played book''', (
      tester,
    ) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await theLibraryIsOpened(tester);
      await theHighlightedTileShowsTheCoverOf(tester, 'Dune');
      await theHighlightedTileShowsTheText(tester, 'Dune');
      await theHighlightedTileShowsTheText(tester, '42%');
    });
    testWidgets('''Highlighted tile comes first''', (tester) async {
      await theLibraryHoldsAndWasPlayedLast(
        tester,
        'Sci-fi/, Anna, Dune, Emma',
        'Dune',
      );
      await theLibraryIsOpened(tester);
      await theTilesAreInThisOrder(tester, 'Dune, Sci-fi, Anna, Emma');
      await onlyIsHighlighted(tester, 'Dune');
    });
    testWidgets('''Highlighted book in a folder''', (tester) async {
      await theFolderHoldsAndWasPlayedLast(
        tester,
        'Sci-fi',
        'Anna, Dune, Emma',
        'Dune',
      );
      await theUserOpensTheFolder(tester, 'Sci-fi');
      await theTilesAreInThisOrder(tester, 'Anna, Dune, Emma');
      await onlyIsHighlighted(tester, 'Dune');
    });
    testWidgets('''Highlighted book in search results''', (tester) async {
      await theLibraryHoldsAndWasPlayedLast(
        tester,
        'Star A, Star B, Star C',
        'Star B',
      );
      await theUserTypesIntoTheSearchField(tester, 'star');
      await theTilesAreInThisOrder(tester, 'Star A, Star B, Star C');
      await onlyIsHighlighted(tester, 'Star B');
    });
    testWidgets('''Highlighted book in selection mode''', (tester) async {
      await theLibraryHoldsAndWasPlayedLast(
        tester,
        'Sci-fi/, Anna, Dune, Emma',
        'Dune',
      );
      await theUserStartsSelectionModeWith(tester, 'Anna');
      await theTilesAreInThisOrder(tester, 'Sci-fi, Anna, Dune, Emma');
      await onlyIsHighlighted(tester, 'Dune');
    });
    testWidgets('''Reorder around the highlighted tile''', (tester) async {
      await theLibraryHoldsAndWasPlayedLast(
        tester,
        'Anna, Dune, Emma, Ulysses',
        'Dune',
      );
      await theUserDragsTheTileOfIntoTheGapBeforeTheTileOf(
        tester,
        'Ulysses',
        'Anna',
      );
      await theTilesAreInThisOrder(tester, 'Dune, Ulysses, Anna, Emma');
      await theStoredOrderIs(tester, 'Ulysses, Anna, Dune, Emma');
    });
    testWidgets('''Sound symbol only while playing''', (tester) async {
      await theMiniPlayerIsVisibleAndPlaying(tester);
      await theHighlightedTileShowsTheSoundSymbol(tester);
      await theUserTapsItsPlaypauseButton(tester);
      await theHighlightedTileShowsNoSoundSymbol(tester);
    });
    testWidgets('''No book to highlight''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Dune', 100);
      await theLibraryIsOpened(tester);
      await noTileIsHighlighted(tester);
    });
    testWidgets('''Last played book deleted''', (tester) async {
      await theLastPlayedBookIsAndTheBookWasPlayedBeforeIt(
        tester,
        'Dune',
        'Emma',
      );
      await theBookIsDeleted(tester, 'Dune');
      await theHighlightedTileShowsTheText(tester, 'Emma');
    });
    testWidgets('''Highlighted tile resumes playback''', (tester) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await theUserTapsTheHighlightedTile(tester);
      await thePlayerIsAskedToPlayFromItsSavedPosition(tester, 'Dune');
      await thePlayerOpens(tester);
    });
    testWidgets('''Highlighted tile labelled''', (tester) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await aScreenReaderFocusesTheHighlightedTile(tester);
      await itIsAnnouncedAs(tester, 'Continue listening: Dune');
      await theHighlightedTileIsAtLeastPointsHighAndWide(tester, 48);
    });
  });
}
