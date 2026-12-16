// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_has_three_kept_candidates_from.dart';
import './../../../steps/the_user_opens_for_the_book.dart';
import './../../../steps/the_candidate_sheet_lists_the_three_candidates_best_first.dart';
import './../../../steps/each_candidate_names_the_plugin.dart';
import './../../../steps/the_user_chooses_the_candidate_by.dart';
import './../../../steps/the_book_row_shows_the_title_and_the_author.dart';
import './../../../steps/the_book_row_shows_the_chosen_candidates_cover.dart';
import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/every_plugin_that_declares_metadata_is_disabled.dart';
import './../../../steps/the_user_opens_the_actions_of_the_book.dart';
import './../../../steps/the_actions_do_not_offer.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/each_candidate_is_one_button_announcing_its_title_author_year_and_plugin_name.dart';
import './../../../steps/each_candidate_has_a_tap_target_of_at_least_points.dart';

void main() {
  group('''Choosing book details from metadata plugins''', () {
    testWidgets('''Review kept candidates''', (tester) async {
      await theBookHasThreeKeptCandidatesFrom(
        tester,
        'dracula',
        'Open Library',
      );
      await theUserOpensForTheBook(tester, 'Review details', 'dracula');
      await theCandidateSheetListsTheThreeCandidatesBestFirst(tester);
      await eachCandidateNamesThePlugin(tester, 'Open Library');
    }, tags: ['wip']);
    testWidgets('''Choose a candidate''', (tester) async {
      await theBookHasThreeKeptCandidatesFrom(
        tester,
        'dracula',
        'Open Library',
      );
      await theUserOpensForTheBook(tester, 'Review details', 'dracula');
      await theUserChoosesTheCandidateBy(tester, 'Dracula', 'Bram Stoker');
      await theBookRowShowsTheTitleAndTheAuthor(
        tester,
        'Dracula',
        'Bram Stoker',
      );
      await theBookRowShowsTheChosenCandidatesCover(tester);
    }, tags: ['wip']);
    testWidgets('''No metadata plugin enabled''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await everyPluginThatDeclaresMetadataIsDisabled(tester);
      await theUserOpensTheActionsOfTheBook(tester, 'Dune');
      await theActionsDoNotOffer(tester, 'Find details online');
    }, tags: ['wip']);
    testWidgets('''Candidate sheet is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSystemTextScaleIs(tester, 200);
      await theBookHasThreeKeptCandidatesFrom(
        tester,
        'dracula',
        'Open Library',
      );
      await theUserOpensForTheBook(tester, 'Review details', 'dracula');
      await eachCandidateIsOneButtonAnnouncingItsTitleAuthorYearAndPluginName(
        tester,
      );
      await eachCandidateHasATapTargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
