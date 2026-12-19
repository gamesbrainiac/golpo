// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_acquisition_history_of_holds_a_completed_credit_acquisition_of_on_march.dart';
import './../../../steps/a_screen_reader_focuses_the_history_record_of.dart';
import './../../../steps/it_reads.dart';

void main() {
  group('''Acquisition audit record screen''', () {
    testWidgets('''History is readable by assistive tech''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theAcquisitionHistoryOfHoldsACompletedCreditAcquisitionOfOnMarch(
        tester,
        'Mock Store',
        'Dracula',
        5,
      );
      await aScreenReaderFocusesTheHistoryRecordOf(tester, 'Dracula');
      await itReads(tester, '5 March, Dracula, 1 credit, completed');
    }, tags: ['wip']);
  });
}
