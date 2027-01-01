// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_opens_the_settings_tab.dart';
import './../../../steps/each_section_of_the_edition_has_one_row_with_its_name_and_an_icon_that_no_other_row_has.dart';
import './../../../steps/the_text_size_is_percent.dart';
import './../../../steps/every_name_and_state_line_is_readable_in_full_and_every_row_opens_its_page.dart';

void main() {
  group('''The Settings tab is an overview''', () {
    testWidgets('''Every section has a row with its own icon''', (
      tester,
    ) async {
      await theListenerOpensTheSettingsTab(tester);
      await eachSectionOfTheEditionHasOneRowWithItsNameAndAnIconThatNoOtherRowHas(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''The overview fits large text''', (tester) async {
      await theTextSizeIsPercent(tester, 200);
      await everyNameAndStateLineIsReadableInFullAndEveryRowOpensItsPage(
        tester,
      );
    }, tags: ['wip']);
  });
}
