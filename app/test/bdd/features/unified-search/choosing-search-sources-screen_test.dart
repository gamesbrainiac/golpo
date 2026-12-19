// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_plugin_declares_the_domain.dart';
import './../../../steps/the_texts_plugin_declares_the_domain.dart';
import './../../../steps/the_sources_sheet_opens.dart';
import './../../../steps/it_lists_with_the_domain.dart';
import './../../../steps/it_shows_the_note.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_sources_sheet_is_open_with_included.dart';
import './../../../steps/a_screen_reader_focuses_the_toggle_of.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_target_is_at_least_points.dart';

void main() {
  group('''Choosing search sources screen''', () {
    testWidgets('''Privacy note shown''', (tester) async {
      await theSearchPluginDeclaresTheDomain(
        tester,
        'Mock Store',
        'catalogue.example.org',
      );
      await theTextsPluginDeclaresTheDomain(
        tester,
        'Project Gutenberg',
        'gutenberg.example.org',
      );
      await theSourcesSheetOpens(tester);
      await itListsWithTheDomain(tester, 'Mock Store', 'catalogue.example.org');
      await itListsWithTheDomain(
        tester,
        'Project Gutenberg',
        'gutenberg.example.org',
      );
      await itShowsTheNote(
        tester,
        'Your query text is sent to the domains each included plugin declares.',
      );
    }, tags: ['wip']);
    testWidgets('''Toggle is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSourcesSheetIsOpenWithIncluded(tester, 'Mock Store');
      await aScreenReaderFocusesTheToggleOf(tester, 'Mock Store');
      await itReads(tester, 'Include Mock Store in search, on');
      await theTargetIsAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
