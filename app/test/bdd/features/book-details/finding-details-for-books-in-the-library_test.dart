// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-details', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_starts_for_three_books_and_one_has_no_match.dart';
import './../../../steps/the_two_others_are_filled_or_offer_their_matches_and_the_user_is_told_that_nothing_was_found_for_the_third.dart';
import './../../../steps/the_user_stops_a_search_through_the_library.dart';
import './../../../steps/no_further_book_is_looked_up_and_the_details_found_so_far_stay.dart';
import './../../../steps/a_source_needs_a_signin_the_user_has_not_made.dart';
import './../../../steps/the_other_sources_are_still_asked_and_the_user_is_told_where_to_sign_in.dart';

void main() {
  group('''Finding details for books in the library''', () {
    testWidgets('''Several books at once''', (tester) async {
      await theUserStartsForThreeBooksAndOneHasNoMatch(
        tester,
        'Find missing details',
      );
      await theTwoOthersAreFilledOrOfferTheirMatchesAndTheUserIsToldThatNothingWasFoundForTheThird(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Stopped search''', (tester) async {
      await theUserStopsASearchThroughTheLibrary(tester);
      await noFurtherBookIsLookedUpAndTheDetailsFoundSoFarStay(tester);
    }, tags: ['wip']);
    testWidgets('''A source that needs a sign-in''', (tester) async {
      await aSourceNeedsASigninTheUserHasNotMade(tester);
      await theOtherSourcesAreStillAskedAndTheUserIsToldWhereToSignIn(tester);
    }, tags: ['wip']);
  });
}
