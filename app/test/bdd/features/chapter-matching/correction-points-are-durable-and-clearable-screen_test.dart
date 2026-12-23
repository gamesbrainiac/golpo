// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_chooses_for_this_book_and_confirms.dart';
import './../../../steps/all_its_points_are_removed_and_the_estimate_falls_back_to_pure_proportion.dart';

void main() {
  group('''Correction points are durable and clearable''', () {
    testWidgets('''Clear corrections''', (tester) async {
      await theUserChoosesForThisBookAndConfirms(tester, 'Clear corrections');
      await allItsPointsAreRemovedAndTheEstimateFallsBackToPureProportion(
        tester,
      );
    }, tags: ['wip']);
  });
}
