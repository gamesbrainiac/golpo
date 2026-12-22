import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

/// Usage: the text scrolls
Future<void> theTextScrolls(WidgetTester tester) async {
  expect(
    readerScroll(tester),
    lessThan(playerTextScenario.scrollBefore!),
    reason: 'the swipe moved the text',
  );
}
