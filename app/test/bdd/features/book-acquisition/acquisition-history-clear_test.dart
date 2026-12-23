// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_acquisition_history_keeps_a_completed_purchase_of.dart';
import './../../../steps/the_acquisition_history_keeps_an_unfinished_purchase_of.dart';
import './../../../steps/the_user_taps_on_the_acquisition_history_screen_and_confirms.dart';
import './../../../steps/the_app_restarts.dart';
import './../../../steps/the_acquisition_history_lists_only.dart';

void main() {
  group('''Acquisition history clear''', () {
    testWidgets('''Acquisition history is cleared''', (tester) async {
      await theAcquisitionHistoryKeepsACompletedPurchaseOf(tester, 'Dracula');
      await theAcquisitionHistoryKeepsAnUnfinishedPurchaseOf(tester, 'Emma');
      await theUserTapsOnTheAcquisitionHistoryScreenAndConfirms(
        tester,
        'Clear acquisition history',
      );
      await theAppRestarts(tester);
      await theAcquisitionHistoryListsOnly(tester, 'Emma');
    });
  });
}
