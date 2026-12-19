// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_rejected_with.dart';
import './../../../steps/the_section_of_shows.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_signin_flow_of_opens.dart';

void main() {
  group('''Per-source sign-in state screen''', () {
    testWidgets('''Auth required offers sign-in''', (tester) async {
      await theSearchTabShowsRejectedWith(
        tester,
        'Mock Store',
        'auth-required',
      );
      await theSectionOfShows(
        tester,
        'Mock Store',
        'Sign in to search Mock Store',
      );
      await theUserTaps(tester, 'Sign in to search Mock Store');
      await theSigninFlowOfOpens(tester, 'Mock Store');
    }, tags: ['wip']);
  });
}
