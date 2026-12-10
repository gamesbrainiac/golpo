import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/continue_card.dart';

import '../support/shell_harness.dart';

/// Usage: the resume control is at least {44} points high and wide
///
/// Releases the screen reader handle the focus step opened.
Future<void> theResumeControlIsAtLeastPointsHighAndWide(
  WidgetTester tester,
  num param1,
) async {
  try {
    final size = tester.getSize(find.byKey(continueResumeKey));
    expect(size.width, greaterThanOrEqualTo(param1));
    expect(size.height, greaterThanOrEqualTo(param1));
  } finally {
    screenReaderHandle?.dispose();
    screenReaderHandle = null;
  }
}
