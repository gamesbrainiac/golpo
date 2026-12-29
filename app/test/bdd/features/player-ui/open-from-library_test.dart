// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_taps_a_book_row.dart';
import './../../../steps/the_book_loads_at_its_saved_position_the_mini_player_appears_and_the_fullscreen_player_opens.dart';
import './../../../steps/the_user_taps_the_highlighted_tile_of_the_library.dart';
import './../../../steps/playback_starts_from_the_saved_position.dart';
import './../../../steps/a_book_is_playing.dart';
import './../../../steps/the_library_deletes_it.dart';
import './../../../steps/playback_stops_and_the_mini_player_is_hidden.dart';

void main() {
  group('''Open the player from the library''', () {
    testWidgets('''Tap a book in the library''', (tester) async {
      await theUserTapsABookRow(tester);
      await theBookLoadsAtItsSavedPositionTheMiniPlayerAppearsAndTheFullscreenPlayerOpens(
        tester,
      );
    });
    testWidgets('''Resume from the highlighted tile''', (tester) async {
      await theUserTapsTheHighlightedTileOfTheLibrary(tester);
      await playbackStartsFromTheSavedPosition(tester);
    });
    testWidgets('''Book deleted while loaded''', (tester) async {
      await aBookIsPlaying(tester);
      await theLibraryDeletesIt(tester);
      await playbackStopsAndTheMiniPlayerIsHidden(tester);
    });
  });
}
