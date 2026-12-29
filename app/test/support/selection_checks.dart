import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import 'library_checks.dart';
import 'library_reveal.dart';

/// Whether selection mode shows (its bar is on screen).
bool get selectionModeShows =>
    find.byKey(selectionBarKey).evaluate().isNotEmpty;

/// Starts selection mode with the row of [title] by a long press.
Future<void> longPressRow(WidgetTester tester, String title) async {
  await revealInLibrary(tester, bookRowFinder(title));
  await tester.longPress(bookRowFinder(title));
  await tester.pumpAndSettle();
}

/// The checkbox of the row of [title] (selection mode only).
Finder rowCheckbox(String title) => find.descendant(
  of: find
      .ancestor(of: bookRowFinder(title), matching: find.byType(RowWithActions))
      .first,
  matching: find.byKey(rowSelectCheckboxKey),
);

/// The custom action labels the row of [title] exposes to a screen reader.
Set<String> rowCustomActions(WidgetTester tester, String title) {
  final data = tester.getSemantics(bookRowFinder(title)).getSemanticsData();
  return {
    for (final id in data.customSemanticsActionIds ?? const <int>[])
      CustomSemanticsAction.getAction(id)!.label!,
  };
}
