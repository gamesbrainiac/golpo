// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_while_the_account_is_signed_out.dart';
import './../../../steps/a_screen_reader_focuses_the_signin_action.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_signin_action_has_a_target_of_at_least_points.dart';

void main() {
  group('''Sign-in hand-off screen''', () {
    testWidgets('''Sign-in accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfFromIsOpenWhileTheAccountIsSignedOut(
        tester,
        'Dracula',
        'Mock Store',
      );
      await aScreenReaderFocusesTheSigninAction(tester);
      await itReads(tester, 'Sign in to Mock Store');
      await theSigninActionHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
