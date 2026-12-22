import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the same paragraph stays at the top of the view
Future<void> theSameParagraphStaysAtTheTopOfTheView(WidgetTester tester) async {
  final rig = readerScenario.open;
  final before = readerScenario.locationBefore!;
  final now = rig.controller.location!;
  expect(now.chapterIndex, before.chapterIndex);
  expect(now.blockIndex, before.blockIndex);
  final row = rig.rowRect(
    tester,
    rig.source.globalIndex(before.chapterIndex, before.blockIndex),
  )!;
  expect(row.top, lessThanOrEqualTo(1));
  expect(row.bottom, greaterThan(0));
}
