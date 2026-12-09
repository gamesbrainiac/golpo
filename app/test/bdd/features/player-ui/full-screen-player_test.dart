// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['player-ui', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_is_loaded.dart';
import './../../../steps/the_user_opens_the_fullscreen_player.dart';
import './../../../steps/all_listed_elements_are_visible_with_the_current_book_data.dart';
import './../../../steps/skip_back_is_seconds_and_skip_forward_is_seconds.dart';
import './../../../steps/the_player_is_shown.dart';
import './../../../steps/the_skip_buttons_show_and.dart';
import './../../../steps/audio_plays_on_the_phone_speaker.dart';
import './../../../steps/the_output_control_shows_the_phone_icon_and_not_the_word_alone.dart';
import './../../../steps/a_book_without_a_cover.dart';
import './../../../steps/a_placeholder_cover_with_the_book_title_initial_is_drawn.dart';

void main() {
  group('''Full-screen player layout''', () {
    testWidgets('''Open the player''', (tester) async {
      await aBookIsLoaded(tester);
      await theUserOpensTheFullscreenPlayer(tester);
      await allListedElementsAreVisibleWithTheCurrentBookData(tester);
    }, tags: ['wip']);
    testWidgets('''Skip labels reflect settings''', (tester) async {
      await skipBackIsSecondsAndSkipForwardIsSeconds(tester, 15, 30);
      await thePlayerIsShown(tester);
      await theSkipButtonsShowAnd(tester, 15, 30);
    }, tags: ['wip']);
    testWidgets('''Output control shows an icon''', (tester) async {
      await audioPlaysOnThePhoneSpeaker(tester);
      await thePlayerIsShown(tester);
      await theOutputControlShowsThePhoneIconAndNotTheWordAlone(
        tester,
        'Phone',
      );
    }, tags: ['wip']);
    testWidgets('''Cover missing''', (tester) async {
      await aBookWithoutACover(tester);
      await thePlayerIsShown(tester);
      await aPlaceholderCoverWithTheBookTitleInitialIsDrawn(tester);
    }, tags: ['wip']);
  });
}
