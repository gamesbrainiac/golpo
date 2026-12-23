import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_view.dart';

import '../support/player_text_harness.dart';
import '../support/player_text_layout_harness.dart';

/// Usage: the text area scrolls
///
/// A swipe on the text moves the text and leaves the player open.
Future<void> theTextAreaScrolls(WidgetTester tester) async {
  final before = readerTop(tester);
  await tester.fling(find.byType(ReaderView), const Offset(0, -300), 1500);
  await settleText(tester);
  expect(readerTop(tester), isNot(before));
  expect(readerShowing, isTrue);
}
