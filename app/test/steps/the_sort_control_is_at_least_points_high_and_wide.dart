import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_sort_button.dart';

import '../support/shell_harness.dart';

/// Usage: the sort control is at least {44} points high and wide
///
/// Releases the screen reader handle the focus step opened.
Future<void> theSortControlIsAtLeastPointsHighAndWide(
  WidgetTester tester,
  num points,
) async {
  try {
    final size = tester.getSize(find.byKey(librarySortButtonKey));
    expect(size.width, greaterThanOrEqualTo(points));
    expect(size.height, greaterThanOrEqualTo(points));
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}
