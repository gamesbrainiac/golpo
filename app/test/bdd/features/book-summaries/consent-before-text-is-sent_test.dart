// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_asks_for_a_summary_for_the_first_time_with_this_address.dart';
import './../../../steps/no_text_is_sent_until_the_user_has_agreed.dart';

void main() {
  group('''Consent before text is sent''', () {
    testWidgets('''First summary with a new address''', (tester) async {
      await theUserAsksForASummaryForTheFirstTimeWithThisAddress(tester);
      await noTextIsSentUntilTheUserHasAgreed(tester);
    }, tags: ['wip', 'widget']);
  });
}
