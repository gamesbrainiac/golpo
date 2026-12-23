import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_picker_sheet.dart';

import '../support/match_review_scenario.dart';
import '../support/player_ui_harness.dart';

/// Usage: each row announces {'Audio chapter 5, Chapter 5, matched to text chapter, Chapter 5'} and the picker is operable without drag gestures at {44} pt targets
///
/// The row is one node with that label and a tap action; the picker opens
/// from it by that action, every entry visible is a tap action of at least
/// the given size, and choosing one needs no drag. It is the last step of its
/// scenario, so the screen reader is released.
Future<void>
eachRowAnnouncesAndThePickerIsOperableWithoutDragGesturesAtPtTargets(
  WidgetTester tester,
  String sentence,
  num points,
) async {
  final row = reviewRow(5);
  final node = tester.getSemantics(row);
  expect(node.label, sentence);
  expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  _activate(tester, row);
  await tester.pumpAndSettle();
  // The picker opens at the current chapter; its neighbours are on screen.
  final entries = [pickerEntry(4), pickerEntry(5), pickerEntry(6)];
  for (final entry in entries) {
    expect(
      tester
          .getSemantics(entry)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    final size = tester.getSize(entry);
    expect(size.height, greaterThanOrEqualTo(points));
    expect(size.width, greaterThanOrEqualTo(points));
  }
  _activate(tester, pickerEntry(6));
  await tester.pumpAndSettle();
  expect(find.byKey(chapterPickerKey), findsNothing);
  releaseScreenReader();
}

/// What a screen reader's double tap does: the node's tap action.
void _activate(WidgetTester tester, Finder finder) {
  final id = tester.getSemantics(finder).id;
  tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
    id,
    SemanticsAction.tap,
  );
}
