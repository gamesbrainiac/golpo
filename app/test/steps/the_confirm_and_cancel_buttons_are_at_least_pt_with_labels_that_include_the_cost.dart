import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';

import '../support/player_ui_harness.dart';
import '../support/spend_sheet_harness.dart';

/// Usage: the confirm and cancel buttons are at least {44} pt with labels that include the cost
///
/// Releases the screen reader: it ends the scenario.
Future<void> theConfirmAndCancelButtonsAreAtLeastPtWithLabelsThatIncludeTheCost(
  WidgetTester tester,
  num points,
) async {
  final credits = spendSheetScenario!.credits;
  final cost = credits == 1 ? '1 credit' : '$credits credits';
  for (final key in [spendConfirmKey, spendCancelKey]) {
    expect(tester.getSemantics(find.byKey(key)).label, contains(cost));
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(points));
    expect(size.height, greaterThanOrEqualTo(points));
  }
  releaseScreenReader();
}
