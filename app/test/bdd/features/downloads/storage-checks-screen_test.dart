// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_downloads_tab_shows_an_entry_that_needs_gb_more.dart';
import './../../../steps/a_screen_reader_focuses_the_entry.dart';
import './../../../steps/it_reads_the_shortfall_in_plain_words_such_as.dart';

void main() {
  group('''Storage checks screen''', () {
    testWidgets('''Storage message is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsAnEntryThatNeedsGbMore(tester, 1.2);
      await aScreenReaderFocusesTheEntry(tester);
      await itReadsTheShortfallInPlainWordsSuchAs(
        tester,
        'Needs 1.2 gigabytes more',
      );
    }, tags: ['wip']);
  });
}
