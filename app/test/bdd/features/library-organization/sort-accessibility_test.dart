// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_sort_is.dart';
import './../../../steps/a_screen_reader_focuses_the_sort_control.dart';
import './../../../steps/the_screen_reader_announces_the_current_sort.dart';
import './../../../steps/the_sort_control_is_at_least_points_high_and_wide.dart';

void main() {
  group('''Sort control accessibility''', () {
    testWidgets('''Sort control accessibility''', (tester) async {
      await theLibraryHasTheBook(tester, 'Dune');
      await theSortIs(tester, 'title');
      await aScreenReaderFocusesTheSortControl(tester);
      await theScreenReaderAnnouncesTheCurrentSort(tester, 'title');
      await theSortControlIsAtLeastPointsHighAndWide(tester, 44);
    }, tags: ['wip']);
  });
}
