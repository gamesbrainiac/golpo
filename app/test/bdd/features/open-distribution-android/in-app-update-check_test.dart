// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-android', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_latest_release_is_newer_than_the_installed_version.dart';
import './../../../steps/the_app_shows_with_the_notes_and_a_download_button.dart';
import './../../../steps/the_installed_version_equals_the_latest.dart';
import './../../../steps/the_app_shows_after_a_manual_check_and_nothing_otherwise.dart';
import './../../../steps/the_lookup_fails_because_the_device_is_offline_or_the_service_limits_requests.dart';
import './../../../steps/the_app_says_the_check_could_not_be_done_right_now_and_tries_again_no_sooner_than_the_next_day_unless_the_user_retries.dart';
import './../../../steps/the_releases_repository_has_no_stable_release.dart';
import './../../../steps/the_app_shows_no_banner_and_a_manual_check_says.dart';
import './../../../steps/the_app_starts_twice_within_hours.dart';
import './../../../steps/only_the_first_start_makes_a_request.dart';

void main() {
  group('''In-app update check''', () {
    testWidgets('''New version exists''', (tester) async {
      await theLatestReleaseIsNewerThanTheInstalledVersion(tester);
      await theAppShowsWithTheNotesAndADownloadButton(
        tester,
        'Version 1.5.0 is available',
      );
    }, tags: ['wip']);
    testWidgets('''Already current''', (tester) async {
      await theInstalledVersionEqualsTheLatest(tester);
      await theAppShowsAfterAManualCheckAndNothingOtherwise(
        tester,
        'You have the latest version',
      );
    }, tags: ['wip']);
    testWidgets('''Rate limit or offline''', (tester) async {
      await theLookupFailsBecauseTheDeviceIsOfflineOrTheServiceLimitsRequests(
        tester,
      );
      await theAppSaysTheCheckCouldNotBeDoneRightNowAndTriesAgainNoSoonerThanTheNextDayUnlessTheUserRetries(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''No stable release yet''', (tester) async {
      await theReleasesRepositoryHasNoStableRelease(tester);
      await theAppShowsNoBannerAndAManualCheckSays(
        tester,
        'You have the latest version',
      );
    }, tags: ['wip']);
    testWidgets('''Checks at most daily''', (tester) async {
      await theAppStartsTwiceWithinHours(tester, 24);
      await onlyTheFirstStartMakesARequest(tester);
    }, tags: ['wip']);
  });
}
