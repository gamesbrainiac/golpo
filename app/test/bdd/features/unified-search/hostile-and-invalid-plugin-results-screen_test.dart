// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_tab_shows_a_result_titled_from.dart';
import './../../../steps/the_row_shows_the_literal_text.dart';
import './../../../steps/the_text_is_not_bold.dart';
import './../../../steps/the_row_contains_no_link.dart';

void main() {
  group('''Hostile plugin text on screen''', () {
    testWidgets('''Markup is shown as text''', (tester) async {
      await theSearchTabShowsAResultTitledFrom(
        tester,
        '<b>Free</b> https://evil.example',
        'Mock Store',
      );
      await theRowShowsTheLiteralText(
        tester,
        '<b>Free</b> https://evil.example',
      );
      await theTextIsNotBold(tester);
      await theRowContainsNoLink(tester);
    }, tags: ['wip']);
  });
}
