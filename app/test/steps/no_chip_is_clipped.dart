import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: no chip is clipped
Future<void> noChipIsClipped(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  final row = tester.getRect(find.byKey(searchChipRowKey));
  final chips = find.descendant(
    of: find.byKey(searchChipRowKey),
    matching: find.byType(ChoiceChip),
  );
  for (var i = 0; i < chips.evaluate().length; i++) {
    final chip = chips.at(i);
    // The row scrolls sideways: bring each chip in, then it must fit whole.
    await tester.ensureVisible(chip);
    await tester.pump();
    final rect = tester.getRect(chip);
    expect(rect.left, greaterThanOrEqualTo(row.left - 0.5), reason: 'chip $i');
    expect(rect.right, lessThanOrEqualTo(row.right + 0.5), reason: 'chip $i');
    expect(rect.top, greaterThanOrEqualTo(row.top - 0.5), reason: 'chip $i');
    expect(rect.bottom, lessThanOrEqualTo(row.bottom + 0.5), reason: 'chip $i');
  }
}
