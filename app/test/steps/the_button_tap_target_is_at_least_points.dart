import 'package:flutter_test/flutter_test.dart';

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
    final size = tester.getSize(find.byTooltip(label));
    expect(size.width, greaterThanOrEqualTo(points));
    expect(size.height, greaterThanOrEqualTo(points));
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}
