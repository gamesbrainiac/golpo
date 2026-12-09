import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

/// Usage: the {'Add books'} button tap target is at least {44} points
///
/// Releases the screen reader handle the focus step opened.
Future<void> theButtonTapTargetIsAtLeastPoints(
  WidgetTester tester,
  String label,
  num points,
) async {
  try {
    // The button is found by its tooltip, or else by its text.
    final byTooltip = find.byTooltip(label);
    final size = tester.getSize(
      byTooltip.evaluate().isNotEmpty
          ? byTooltip
          : find.ancestor(
              of: find.text(label),
              matching: find.bySubtype<ButtonStyleButton>(),
            ),
    );
    expect(size.width, greaterThanOrEqualTo(points));
    expect(size.height, greaterThanOrEqualTo(points));
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}
