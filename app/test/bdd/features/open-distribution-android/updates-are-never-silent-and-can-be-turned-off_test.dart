// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-android', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_new_version_is_announced.dart';
import './../../../steps/nothing_is_downloaded_until_the_user_taps_download.dart';
import './../../../steps/the_user_turns_off.dart';
import './../../../steps/no_request_is_made_to_the_releases_repository_including_on_later_launches.dart';
import './../../../steps/a_screen_reader_focuses_the_update_banner.dart';
import './../../../steps/it_announces_the_version_the_notes_summary_and_the_download_action_and_the_target_is_at_least_pt.dart';

void main() {
  group('''Updates are never silent and can be turned off''', () {
    testWidgets('''Download is user-initiated''', (tester) async {
      await aNewVersionIsAnnounced(tester);
      await nothingIsDownloadedUntilTheUserTapsDownload(tester);
    }, tags: ['wip']);
    testWidgets('''Check turned off''', (tester) async {
      await theUserTurnsOff(tester, 'Check for updates');
      await noRequestIsMadeToTheReleasesRepositoryIncludingOnLaterLaunches(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Update control is accessible''', (tester) async {
      await aScreenReaderFocusesTheUpdateBanner(tester);
      await itAnnouncesTheVersionTheNotesSummaryAndTheDownloadActionAndTheTargetIsAtLeastPt(
        tester,
        44,
      );
    }, tags: ['wip']);
  });
}
