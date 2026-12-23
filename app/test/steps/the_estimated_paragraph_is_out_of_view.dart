import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated paragraph is out of view
Future<void> theEstimatedParagraphIsOutOfView(WidgetTester tester) async {
  final f = followScenario;
  final facts = f.controller.viewportFacts(1, f.estimatedBlock, 0);
  expect(facts.blockInView, isFalse);
}
