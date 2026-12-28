import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: nothing on the page is highlighted
Future<void> nothingOnThePageIsHighlighted(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    expect(markedText(tester), isNull);
    await tester.pump(const Duration(milliseconds: 100));
  }
  expectNoHighlight(tester);
}
