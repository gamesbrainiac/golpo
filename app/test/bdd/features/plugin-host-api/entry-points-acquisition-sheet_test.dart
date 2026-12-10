// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-host-api', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_confirmation_sheet_for_from_costing_credit.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_confirmation_sheet.dart';
import './../../../steps/it_announces_the_title_the_plugin_name_and_the_cost.dart';
import './../../../steps/the_confirm_and_cancel_buttons_are_at_least_pt_with_labels_that_include_the_cost.dart';

void main() {
  group('''Acquisition confirmation sheet accessibility''', () {
    testWidgets('''Confirmation sheet is accessible''', (tester) async {
      await aConfirmationSheetForFromCostingCredit(
        tester,
        'Dracula',
        'Mock Store',
        1,
      );
      await aScreenReaderIsOn(tester);
      await aScreenReaderFocusesTheConfirmationSheet(tester);
      await itAnnouncesTheTitleThePluginNameAndTheCost(
        tester,
        'Dracula',
        'Mock Store',
        '1 credit',
      );
      await theConfirmAndCancelButtonsAreAtLeastPtWithLabelsThatIncludeTheCost(
        tester,
        44,
      );
    }, tags: ['wip']);
  });
}
