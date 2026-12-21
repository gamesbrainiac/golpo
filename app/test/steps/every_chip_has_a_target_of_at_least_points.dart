import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: every chip has a target of at least {44} points
Future<void> everyChipHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  final chips = find.descendant(
    of: find.byKey(searchChipRowKey),
    matching: find.byType(ChoiceChip),
  );
  expect(chips, findsAtLeastNWidgets(3));
  for (final node in chips.evaluate()) {
    final rect = tester.getRect(find.byElementPredicate((x) => x == node));
    expect(rect.width, greaterThanOrEqualTo(param1));
    expect(rect.height, greaterThanOrEqualTo(param1));
  }
  // The semantics target of each chip is as big.
  for (final id in [null, 'library']) {
    final size = tester.getSemantics(find.byKey(searchChipKey(id))).rect.size;
    expect(size.height, greaterThanOrEqualTo(param1));
    expect(size.width, greaterThanOrEqualTo(param1));
  }
}
