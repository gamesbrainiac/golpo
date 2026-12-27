// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_activity_log_of_a_plugin_holds_requests_of_them_failed_and_messages.dart';
import './../../../steps/the_user_narrows_the_activity_log_to_failed_requests.dart';
import './../../../steps/exactly_the_failed_requests_are_listed.dart';
import './../../../steps/the_activity_log_of_a_plugin_holds_a_failed_request.dart';
import './../../../steps/the_user_opens_that_request_at_points_width_and_percent_text.dart';
import './../../../steps/its_address_status_duration_and_cause_can_be_read_without_cutting.dart';
import './../../../steps/a_screen_reader_reads_them_in_that_order.dart';
import './../../../steps/the_activity_log_of_a_plugin_holds_contents_from_the_detailed_log.dart';
import './../../../steps/the_user_exports_the_activity_log.dart';
import './../../../steps/golpo_first_says_that_it_may_hold_personal_data.dart';
import './../../../steps/the_exported_file_holds_every_entry_shown.dart';
import './../../../steps/the_user_clears_the_activity_log_and_confirms.dart';
import './../../../steps/its_messages_and_request_entries_are_gone.dart';

void main() {
  group('''Requests in the activity log''', () {
    testWidgets('''Failed requests only''', (tester) async {
      await theActivityLogOfAPluginHoldsRequestsOfThemFailedAndMessages(
        tester,
        10,
        2,
        3,
      );
      await theUserNarrowsTheActivityLogToFailedRequests(tester);
      await exactlyTheFailedRequestsAreListed(tester, 2);
    });
    testWidgets('''Entry opened in full''', (tester) async {
      await theActivityLogOfAPluginHoldsAFailedRequest(tester);
      await theUserOpensThatRequestAtPointsWidthAndPercentText(
        tester,
        320,
        200,
      );
      await itsAddressStatusDurationAndCauseCanBeReadWithoutCutting(tester);
      await aScreenReaderReadsThemInThatOrder(tester);
    });
    testWidgets('''Export with a warning''', (tester) async {
      await theActivityLogOfAPluginHoldsContentsFromTheDetailedLog(tester);
      await theUserExportsTheActivityLog(tester);
      await golpoFirstSaysThatItMayHoldPersonalData(tester);
      await theExportedFileHoldsEveryEntryShown(tester);
    });
    testWidgets('''Log cleared''', (tester) async {
      await theActivityLogOfAPluginHoldsRequestsOfThemFailedAndMessages(
        tester,
        10,
        2,
        3,
      );
      await theUserClearsTheActivityLogAndConfirms(tester);
      await itsMessagesAndRequestEntriesAreGone(tester);
    });
  });
}
