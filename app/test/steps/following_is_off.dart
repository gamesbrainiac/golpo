import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: following is off
///
/// The user read on by hand, far from the estimated paragraph.
Future<void> followingIsOff(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 3);
  await f.userDrag(tester, dy: -900);
  await f.tick(tester, 3);
  expect(f.indicatorText(tester), 'Estimated position, off');
  expect(f.markerBlock(tester), isNull, reason: 'the estimate is far away');
}
