import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';

import '../support/player_text_layout_harness.dart';

/// Usage: the column is centred
///
/// The paragraph sits in the middle of the reader's area, give or take the
/// strip kept free for the "audio is about here" marker.
Future<void> theColumnIsCentred(WidgetTester tester) async {
  final slot = tester.getRect(find.byKey(playerTextSlotKey));
  final box = paragraphRect(tester, 'C1P12S1');
  expect(
    ((box.left + box.right) / 2 - slot.center.dx).abs(),
    lessThanOrEqualTo(readerGutterWidth),
  );
  expect(box.left, greaterThan(slot.left));
  expect(box.right, lessThan(slot.right));
}
