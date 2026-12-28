import 'package:flutter_test/flutter_test.dart';

import '../support/reader_highlight_checks.dart';

/// Usage: the highlight is gone
Future<void> theHighlightIsGone(WidgetTester tester) async {
  expect(markedText(tester), isNull);
}
