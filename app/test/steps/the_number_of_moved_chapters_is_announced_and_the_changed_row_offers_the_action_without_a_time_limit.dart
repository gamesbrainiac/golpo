import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_scenario.dart';
import '../support/player_ui_harness.dart';

/// Usage: the number of moved chapters is announced and the changed row offers the action {'Undo this change'} without a time limit
///
/// It is the last step of its scenario, so the screen reader is released.
Future<void>
theNumberOfMovedChaptersIsAnnouncedAndTheChangedRowOffersTheActionWithoutATimeLimit(
  WidgetTester tester,
  String action,
) async {
  expect(reviewRig.said.last, contains('18 later chapters moved too'));
  await tester.pump(const Duration(minutes: 10));
  final node = tester.getSemantics(reviewRow(5));
  final id = CustomSemanticsAction.getIdentifier(
    CustomSemanticsAction(label: action),
  );
  expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
  tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
    node.id,
    SemanticsAction.customAction,
    id,
  );
  await tester.pumpAndSettle();
  expect(reviewRig.said.last, startsWith('Change undone.'));
  expect(reviewRig.port.rows[4].text, 4);
  releaseScreenReader();
}
