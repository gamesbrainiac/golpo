// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_search_tab_shows_the_text_result_by_from_in_the_formats.dart';
import './../../../steps/the_screen_reader_focuses_the_result.dart';
import './../../../steps/it_reads.dart';

void main() {
  group('''Texts plugins in search screen''', () {
    testWidgets('''Text result is labelled''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSearchTabShowsTheTextResultByFromInTheFormats(
        tester,
        'Dracula',
        'Bram Stoker',
        'Project Gutenberg',
        'EPUB and HTML',
      );
      await theScreenReaderFocusesTheResult(tester, 'Dracula');
      await itReads(
        tester,
        'Dracula, Bram Stoker, Project Gutenberg, free text, EPUB and HTML',
      );
    }, tags: ['wip']);
  });
}
