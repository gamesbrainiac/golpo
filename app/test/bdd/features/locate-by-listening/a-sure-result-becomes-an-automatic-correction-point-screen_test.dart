// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_has_scrolled_away_and_the_text_no_longer_follows.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_page_does_not_move_and_the_text_goes_to_the_found_place_when_following_is_turned_on_again.dart';

void main() {
  group('''A sure result becomes an automatic correction point''', () {
    testWidgets('''Free reading is not disturbed''', (tester) async {
      await theListenerHasScrolledAwayAndTheTextNoLongerFollows(tester);
      await aPauseFindsThePlace(tester);
      await thePageDoesNotMoveAndTheTextGoesToTheFoundPlaceWhenFollowingIsTurnedOnAgain(
        tester,
      );
    }, tags: ['wip']);
  });
}
