import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the user scrolled far from the estimate
Future<void> theUserScrolledFarFromTheEstimate(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 3);
  await f.userDrag(tester, dy: -1500);
  await f.tick(tester, 2);
}
