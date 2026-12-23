import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_layout_harness.dart';

/// Usage: the same paragraph stays in view
///
/// The place noted before the window changed is still on the top line of the
/// reader.
Future<void> theSameParagraphStaysInView(WidgetTester tester) async {
  final before = layoutScenario.before;
  expect(before, isNotNull, reason: 'a step must note the place first');
  expectTopHolds(tester, layoutStart, 'after the window changed');
  expect(readerTop(tester).blockIndex, before!.blockIndex);
}
