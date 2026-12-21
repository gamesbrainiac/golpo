// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_downloads_tab_shows_with_file_of_complete.dart';
import './../../../steps/the_user_looks_at_the_entry.dart';
import './../../../steps/is_available.dart';
import './../../../steps/tapping_starts_playback_of_file.dart';
import './../../../steps/the_downloads_tab_shows_with_no_file_complete.dart';
import './../../../steps/no_action_is_shown.dart';

void main() {
  group('''Play while downloading screen''', () {
    testWidgets('''Play after first file''', (tester) async {
      await theDownloadsTabShowsWithFileOfComplete(tester, 'Dracula', 1, 12);
      await theUserLooksAtTheEntry(tester);
      await isAvailable(tester, 'Play');
      await tappingStartsPlaybackOfFile(tester, 'Play', 1);
    }, tags: ['wip']);
    testWidgets('''No play before first file''', (tester) async {
      await theDownloadsTabShowsWithNoFileComplete(tester, 'Dracula');
      await theUserLooksAtTheEntry(tester);
      await noActionIsShown(tester, 'Play');
    }, tags: ['wip']);
  });
}
