// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_text_entry_is_downloading_in_the_background.dart';
import './../../../steps/the_downloads_tab_is_displayed.dart';
import './../../../steps/only_the_downloads_tab_shows_the_text_entry.dart';
import './../../../steps/no_notification_or_live_activity_is_posted.dart';

void main() {
  group('''Download kinds and hand-off screen''', () {
    testWidgets('''Text entries are quiet''', (tester) async {
      await aTextEntryIsDownloadingInTheBackground(tester);
      await theDownloadsTabIsDisplayed(tester);
      await onlyTheDownloadsTabShowsTheTextEntry(tester);
      await noNotificationOrLiveActivityIsPosted(tester);
    }, tags: ['wip']);
  });
}
