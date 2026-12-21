import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_results.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';

/// Usage: a screen reader focuses the {'Show more'} control of {'Mock Store'}
Future<void> aScreenReaderFocusesTheControlOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final control = find.byKey(searchFooterActionKey(sourceIdOf(param2)));
  await tester.ensureVisible(control);
  await tester.pump();
  focusOn(tester, control);
}
