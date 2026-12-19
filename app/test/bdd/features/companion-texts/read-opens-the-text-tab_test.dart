// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_the_library_book_is_linked_to_the_epub_of_from_with_of_chapters_matched.dart';
import './../../../steps/the_book_is_not_playing.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_player_opens_for_with_the_text_tab_selected.dart';
import './../../../steps/playback_remains_paused.dart';
import './../../../steps/the_book_is_playing.dart';
import './../../../steps/a_confirmation_asks_whether_to_switch_the_player_to.dart';
import './../../../steps/nothing_changes_if_the_user_cancels_the_confirmation.dart';

void main() {
  group('''Read opens the Text tab''', () {
    testWidgets('''Read from the card''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
        tester,
        'Dracula',
        'Dracula',
        '1.1 MB',
        'Project Gutenberg',
        24,
        24,
      );
      await theBookIsNotPlaying(tester, 'Dracula');
      await theUserTaps(tester, 'Read');
      await thePlayerOpensForWithTheTextTabSelected(tester, 'Dracula');
      await playbackRemainsPaused(tester);
    }, tags: ['wip']);
    testWidgets('''Another book is playing''', (tester) async {
      await theBookIsPlaying(tester, 'Dune');
      await theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
        tester,
        'Dracula',
        'Dracula',
        '1.1 MB',
        'Project Gutenberg',
        24,
        24,
      );
      await theUserTaps(tester, 'Read');
      await aConfirmationAsksWhetherToSwitchThePlayerTo(tester, 'Dracula');
      await nothingChangesIfTheUserCancelsTheConfirmation(tester);
    }, tags: ['wip']);
  });
}
