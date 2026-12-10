import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/relocate_harness.dart';
import '../support/shell_harness.dart';

/// Usage: its row shows a {'File missing'} state and a screen reader announces it
///
/// The row shows [param1] as its state, and its spoken label says that the
/// file is missing and the book cannot be played. Releases the screen reader.
Future<void> itsRowShowsAStateAndAScreenReaderAnnouncesIt(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(
      of: bookRowFinder(missingBookTitle),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
  expect(
    tester.getSemantics(bookRowFinder(missingBookTitle)).label,
    contains('file missing, cannot be played'),
  );
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}
