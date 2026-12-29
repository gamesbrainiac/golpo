import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the highlighted tile is at least {48} points high and wide
///
/// Releases the screen reader handle the focus step opened.
Future<void> theHighlightedTileIsAtLeastPointsHighAndWide(
  WidgetTester tester,
  num param1,
) async {
  try {
    final size = tester.getSize(highlightedTile);
    expect(size.width, greaterThanOrEqualTo(param1));
    expect(size.height, greaterThanOrEqualTo(param1));
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}
