// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_finishes_while_the_app_is_in_the_background.dart';
import './../../../steps/the_finished_notification_is_shown.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/tapping_it_opens_the_book.dart';
import './../../../steps/an_entry_needs_the_user_for_signin_storage_or_verification.dart';
import './../../../steps/the_attention_notification_is_shown.dart';
import './../../../steps/one_notification_states_the_reason.dart';
import './../../../steps/tapping_its_body_opens_the_downloads_tab.dart';
import './../../../steps/notification_permission_is_denied.dart';
import './../../../steps/a_download_runs.dart';
import './../../../steps/downloads_continue.dart';
import './../../../steps/the_downloads_tab_shows_a_oneline_hint.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_reads_the_notification_actions.dart';
import './../../../steps/each_action_has_a_text_label_such_as.dart';

void main() {
  group('''Background transfer and notifications screen''', () {
    testWidgets('''Completion notification''', (tester) async {
      await aBookFinishesWhileTheAppIsInTheBackground(tester);
      await theFinishedNotificationIsShown(tester);
      await itReads(tester, 'Dracula is ready');
      await tappingItOpensTheBook(tester);
    }, tags: ['wip']);
    testWidgets('''Attention notification''', (tester) async {
      await anEntryNeedsTheUserForSigninStorageOrVerification(tester);
      await theAttentionNotificationIsShown(tester);
      await oneNotificationStatesTheReason(tester);
      await tappingItsBodyOpensTheDownloadsTab(tester);
    }, tags: ['wip']);
    testWidgets('''Permission denied''', (tester) async {
      await notificationPermissionIsDenied(tester);
      await aDownloadRuns(tester);
      await downloadsContinue(tester);
      await theDownloadsTabShowsAOnelineHint(tester, 'Notifications are off');
    }, tags: ['wip']);
    testWidgets('''Notification is labelled''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aScreenReaderReadsTheNotificationActions(tester);
      await eachActionHasATextLabelSuchAs(tester, 'Pause Dracula');
    }, tags: ['wip']);
  });
}
