import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: nothing is highlighted
Future<void> nothingIsHighlighted(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    expect(markedText(tester), isNull);
    await listeningTab.let(tester, const Duration(milliseconds: 100));
  }
}
