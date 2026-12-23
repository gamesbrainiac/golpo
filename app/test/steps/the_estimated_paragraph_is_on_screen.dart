import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated paragraph is on screen
Future<void> theEstimatedParagraphIsOnScreen(WidgetTester tester) async {
  final f = await openAutoScroll(tester);
  await f.tick(tester, 3);
  final facts = f.controller.viewportFacts(1, f.estimatedBlock, 0);
  expect(facts.blockInView, isTrue);
}
