// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_details_call_of_has_not_resolved.dart';
import './../../../steps/the_user_taps_the_search_result_by_from.dart';
import './../../../steps/and_are_visible.dart';
import './../../../steps/a_loading_state_is_shown_for_the_details.dart';
import './../../../steps/the_details_call_of_rejects_with.dart';
import './../../../steps/the_screen_shows_an_error_naming_with_the_action.dart';

void main() {
  group('''Details loading and failure screen''', () {
    testWidgets('''Instant header''', (tester) async {
      await theDetailsCallOfHasNotResolved(tester, 'Mock Store');
      await theUserTapsTheSearchResultByFrom(
        tester,
        'Dracula',
        'Bram Stoker',
        'Mock Store',
      );
      await andAreVisible(tester, 'Dracula', 'Bram Stoker');
      await aLoadingStateIsShownForTheDetails(tester);
    }, tags: ['wip']);
    testWidgets('''Network failure offers retry''', (tester) async {
      await theDetailsCallOfRejectsWith(tester, 'Mock Store', 'network');
      await theUserTapsTheSearchResultByFrom(
        tester,
        'Dracula',
        'Bram Stoker',
        'Mock Store',
      );
      await theScreenShowsAnErrorNamingWithTheAction(
        tester,
        'Mock Store',
        'Try again',
      );
      await andAreVisible(tester, 'Dracula', 'Bram Stoker');
    }, tags: ['wip']);
  });
}
