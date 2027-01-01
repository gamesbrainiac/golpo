// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_turns_off_on_the_downloads_page_and_goes_back.dart';
import './../../../steps/the_downloads_row_says_that_downloads_also_use_mobile_data.dart';
import './../../../steps/golpo_can_no_longer_open_the_watched_folder.dart';
import './../../../steps/the_watched_folder_row_says_so_in_words.dart';
import './../../../steps/the_state_of_a_section_cannot_be_read.dart';
import './../../../steps/its_row_shows_no_line_and_a_tap_opens_its_page.dart';

void main() {
  group('''A row says how its section is set''', () {
    testWidgets('''The state follows a change''', (tester) async {
      await theListenerTurnsOffOnTheDownloadsPageAndGoesBack(
        tester,
        'Download over Wi-Fi only',
      );
      await theDownloadsRowSaysThatDownloadsAlsoUseMobileData(tester);
    }, tags: ['wip']);
    testWidgets('''A problem shows in the row''', (tester) async {
      await golpoCanNoLongerOpenTheWatchedFolder(tester);
      await theWatchedFolderRowSaysSoInWords(tester);
    }, tags: ['wip']);
    testWidgets('''A state that cannot be read does not block the page''', (
      tester,
    ) async {
      await theStateOfASectionCannotBeRead(tester);
      await itsRowShowsNoLineAndATapOpensItsPage(tester);
    }, tags: ['wip']);
  });
}
