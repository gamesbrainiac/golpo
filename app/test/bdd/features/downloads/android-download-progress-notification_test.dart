// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/android_with_at_percent_mb_of_mb_minutes_left_and_queued.dart';
import './../../../steps/the_notification_is_shown.dart';
import './../../../steps/it_shows_and.dart';
import './../../../steps/android_with_a12file_title_and_two_queued_titles.dart';
import './../../../steps/files_complete_one_after_another.dart';
import './../../../steps/a_single_notification_is_updated.dart';
import './../../../steps/none_is_added.dart';
import './../../../steps/the_progress_notification_is_shown_and_the_app_is_in_the_background.dart';
import './../../../steps/the_user_taps_on_the_notification.dart';
import './../../../steps/all_active_transfers_pause.dart';
import './../../../steps/the_action_becomes.dart';
import './../../../steps/the_progress_notification_is_shown.dart';
import './../../../steps/the_app_opens_a_confirmation_before_anything_is_cancelled.dart';
import './../../../steps/the_last_title_finishes.dart';
import './../../../steps/no_entry_remains_active_or_queued.dart';
import './../../../steps/the_progress_notification_is_removed.dart';
import './../../../steps/the_service_stops.dart';

void main() {
  group('''Android download progress notification''', () {
    testWidgets('''Summary content''', (tester) async {
      await androidWithAtPercentMbOfMbMinutesLeftAndQueued(
        tester,
        'Dracula',
        42,
        210,
        500,
        12,
        2,
      );
      await theNotificationIsShown(tester);
      await itShowsAnd(
        tester,
        'Dracula',
        '42%',
        '210 MB of 500 MB',
        '12 min left',
        '2 queued',
      );
    }, tags: ['wip']);
    testWidgets('''One notification for many files''', (tester) async {
      await androidWithA12fileTitleAndTwoQueuedTitles(tester);
      await filesCompleteOneAfterAnother(tester);
      await aSingleNotificationIsUpdated(tester);
      await noneIsAdded(tester);
    }, tags: ['wip']);
    testWidgets('''Pause from the notification''', (tester) async {
      await theProgressNotificationIsShownAndTheAppIsInTheBackground(tester);
      await theUserTapsOnTheNotification(tester, 'Pause');
      await allActiveTransfersPause(tester);
      await theActionBecomes(tester, 'Resume');
    }, tags: ['wip']);
    testWidgets('''Cancel from the notification asks first''', (tester) async {
      await theProgressNotificationIsShown(tester);
      await theUserTapsOnTheNotification(tester, 'Cancel');
      await theAppOpensAConfirmationBeforeAnythingIsCancelled(tester);
    }, tags: ['wip']);
    testWidgets('''Queue empties''', (tester) async {
      await theLastTitleFinishes(tester);
      await noEntryRemainsActiveOrQueued(tester);
      await theProgressNotificationIsRemoved(tester);
      await theServiceStops(tester);
    }, tags: ['wip']);
  });
}
