// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_live_activity_is_shown.dart';
import './../../../steps/the_queue_empties.dart';
import './../../../steps/the_activity_shows_the_last_finished_title_for_a_few_seconds_then_ends.dart';
import './../../../steps/the_finished_notification_is_the_only_trace.dart';
import './../../../steps/the_user_disabled_live_activities_for_golpo.dart';
import './../../../steps/a_download_starts.dart';
import './../../../steps/no_live_activity_is_requested.dart';
import './../../../steps/downloads_run_normally.dart';
import './../../../steps/the_app_is_suspended_during_a_multifile_download.dart';
import './../../../steps/a_file_completes_and_the_system_wakes_the_app.dart';
import './../../../steps/the_activity_updates_to_the_new_progress.dart';
import './../../../steps/the_activity_does_not_change_between_file_completions.dart';

void main() {
  group('''iOS download Live Activity''', () {
    testWidgets('''Activity ends''', (tester) async {
      await theLiveActivityIsShown(tester);
      await theQueueEmpties(tester);
      await theActivityShowsTheLastFinishedTitleForAFewSecondsThenEnds(tester);
      await theFinishedNotificationIsTheOnlyTrace(tester);
    }, tags: ['wip']);
    testWidgets('''Live Activities disabled''', (tester) async {
      await theUserDisabledLiveActivitiesForGolpo(tester);
      await aDownloadStarts(tester);
      await noLiveActivityIsRequested(tester);
      await downloadsRunNormally(tester);
    }, tags: ['wip']);
    testWidgets('''Suspended app''', (tester) async {
      await theAppIsSuspendedDuringAMultifileDownload(tester);
      await aFileCompletesAndTheSystemWakesTheApp(tester);
      await theActivityUpdatesToTheNewProgress(tester);
      await theActivityDoesNotChangeBetweenFileCompletions(tester);
    }, tags: ['wip']);
  });
}
