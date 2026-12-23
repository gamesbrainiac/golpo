import 'package:flutter_test/flutter_test.dart';

import '../support/link_text_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: a screen reader focuses the text result {'Dracula'}
Future<void> aScreenReaderFocusesTheTextResult(
  WidgetTester tester,
  String title,
) async {
  expect(find.text(title), findsWidgets);
  focusOn(tester, find.byKey(linkScenario.resultKey!));
}
