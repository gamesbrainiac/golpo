import 'package:flutter_test/flutter_test.dart';

import '../support/highlighted_harness.dart';

/// Usage: only {'Dune'} is highlighted
Future<void> onlyIsHighlighted(WidgetTester tester, String param1) async {
  expect(highlightedTitles(), [param1]);
}
