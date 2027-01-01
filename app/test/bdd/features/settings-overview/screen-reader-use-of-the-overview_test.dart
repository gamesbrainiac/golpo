// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_reaches_the_downloads_row.dart';
import './../../../steps/it_says_the_name_and_the_state_as_one_button_and_nothing_about_the_icon.dart';

void main() {
  group('''Screen reader use of the overview''', () {
    testWidgets('''A row is read as one button''', (tester) async {
      await aScreenReaderReachesTheDownloadsRow(tester);
      await itSaysTheNameAndTheStateAsOneButtonAndNothingAboutTheIcon(tester);
    }, tags: ['wip']);
  });
}
