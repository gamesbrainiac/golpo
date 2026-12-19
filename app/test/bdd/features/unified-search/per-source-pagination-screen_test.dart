// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_search_tab_shows_a_control_in_the_section_of.dart';
import './../../../steps/a_screen_reader_focuses_the_control_of.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_target_is_at_least_points.dart';

void main() {
  group('''Per-source pagination screen''', () {
    testWidgets('''Show more is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSearchTabShowsAControlInTheSectionOf(
        tester,
        'Show more',
        'Mock Store',
      );
      await aScreenReaderFocusesTheControlOf(tester, 'Show more', 'Mock Store');
      await itReads(tester, 'Show more results from Mock Store');
      await theTargetIsAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
