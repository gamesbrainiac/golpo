// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_with_a_linked_text.dart';
import './../../../steps/the_player_opens.dart';
import './../../../steps/the_header_shows_a_cover_text_switch_with_cover_selected.dart';
import './../../../steps/a_playing_book_with_a_linked_text.dart';
import './../../../steps/the_user_selects_text.dart';
import './../../../steps/the_reader_replaces_the_cover.dart';
import './../../../steps/the_scrubber_transport_and_control_row_stay_visible.dart';
import './../../../steps/playback_is_unaffected.dart';
import './../../../steps/a_book_without_a_linked_text.dart';
import './../../../steps/no_cover_text_switch_is_shown.dart';
import './../../../steps/a_book_with_a_linked_text_and_the_user_left_the_player_on_text.dart';
import './../../../steps/the_same_books_player_is_reopened.dart';
import './../../../steps/the_text_tab_is_selected.dart';

void main() {
  group('''Cover and Text switch in the player''', () {
    testWidgets('''Switch appears with a text''', (tester) async {
      await aBookWithALinkedText(tester);
      await thePlayerOpens(tester);
      await theHeaderShowsACoverTextSwitchWithCoverSelected(tester);
    }, tags: ['wip']);
    testWidgets('''Text keeps controls visible''', (tester) async {
      await aPlayingBookWithALinkedText(tester);
      await theUserSelectsText(tester);
      await theReaderReplacesTheCover(tester);
      await theScrubberTransportAndControlRowStayVisible(tester);
      await playbackIsUnaffected(tester);
    }, tags: ['wip']);
    testWidgets('''No text, no switch''', (tester) async {
      await aBookWithoutALinkedText(tester);
      await thePlayerOpens(tester);
      await noCoverTextSwitchIsShown(tester);
    }, tags: ['wip']);
    testWidgets('''Switch is remembered per book''', (tester) async {
      await aBookWithALinkedTextAndTheUserLeftThePlayerOnText(tester);
      await theSameBooksPlayerIsReopened(tester);
      await theTextTabIsSelected(tester);
    }, tags: ['wip']);
  });
}
