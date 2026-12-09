// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_last_played_book_is_at_progress.dart';
import './../../../steps/the_library_is_opened.dart';
import './../../../steps/the_continuelistening_card_shows_the_cover_of.dart';
import './../../../steps/the_continuelistening_card_shows_the_text.dart';
import './../../../steps/the_continuelistening_card_has_a_resume_control.dart';
import './../../../steps/the_library_has_the_book_at_progress.dart';
import './../../../steps/the_continuelistening_card_is_not_shown.dart';
import './../../../steps/the_last_played_book_is_and_the_book_was_played_before_it.dart';
import './../../../steps/the_book_is_deleted.dart';
import './../../../steps/the_user_taps_the_resume_control.dart';
import './../../../steps/the_player_is_asked_to_play_from_its_saved_position.dart';
import './../../../steps/the_player_opens.dart';
import './../../../steps/a_screen_reader_focuses_the_resume_control.dart';
import './../../../steps/the_screen_reader_announces.dart';
import './../../../steps/the_resume_control_is_at_least_points_high_and_wide.dart';

void main() {
  group('''Continue listening card''', () {
    testWidgets('''Card shows last played''', (tester) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await theLibraryIsOpened(tester);
      await theContinuelisteningCardShowsTheCoverOf(tester, 'Dune');
      await theContinuelisteningCardShowsTheText(tester, 'Dune');
      await theContinuelisteningCardShowsTheText(tester, '42%');
      await theContinuelisteningCardHasAResumeControl(tester);
    }, tags: ['wip']);
    testWidgets('''No unfinished book played''', (tester) async {
      await theLibraryHasTheBookAtProgress(tester, 'Dune', 100);
      await theLibraryIsOpened(tester);
      await theContinuelisteningCardIsNotShown(tester);
    }, tags: ['wip']);
    testWidgets('''Last played book deleted''', (tester) async {
      await theLastPlayedBookIsAndTheBookWasPlayedBeforeIt(
        tester,
        'Dune',
        'Emma',
      );
      await theBookIsDeleted(tester, 'Dune');
      await theContinuelisteningCardShowsTheText(tester, 'Emma');
    }, tags: ['wip']);
    testWidgets('''Resume starts playback''', (tester) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await theUserTapsTheResumeControl(tester);
      await thePlayerIsAskedToPlayFromItsSavedPosition(tester, 'Dune');
      await thePlayerOpens(tester);
    }, tags: ['wip']);
    testWidgets('''Resume control labelled''', (tester) async {
      await theLastPlayedBookIsAtProgress(tester, 'Dune', 42);
      await aScreenReaderFocusesTheResumeControl(tester);
      await theScreenReaderAnnounces(tester, 'Resume Dune');
      await theResumeControlIsAtLeastPointsHighAndWide(tester, 44);
    }, tags: ['wip']);
  });
}
