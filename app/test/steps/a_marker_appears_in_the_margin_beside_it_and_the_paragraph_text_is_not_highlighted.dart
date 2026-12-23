import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: a marker appears in the margin beside it and the paragraph text is not highlighted
Future<void>
aMarkerAppearsInTheMarginBesideItAndTheParagraphTextIsNotHighlighted(
  WidgetTester tester,
) async {
  final f = followScenario;
  final block = f.markerBlock(tester);
  expect(block, f.global(1, f.estimatedBlock));
  final mark = f.markerRect(tester)!;
  final row = tester.getRect(find.byKey(readerBlockKey(block!)));
  final gutter = tester.getRect(find.byKey(readerGutterKey(block)));
  // In the gutter beside the paragraph, not over its text.
  expect(mark.left, greaterThanOrEqualTo(gutter.left));
  expect(mark.right, lessThanOrEqualTo(gutter.right));
  expect(gutter.width, readerGutterWidth);
  expect(mark.center.dy, inInclusiveRange(row.top, row.bottom));
  expectNoHighlight(tester);
}
