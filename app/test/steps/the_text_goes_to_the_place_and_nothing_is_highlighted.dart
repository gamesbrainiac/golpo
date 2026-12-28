import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the text goes to the place and nothing is highlighted
Future<void> theTextGoesToThePlaceAndNothingIsHighlighted(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  for (var i = 0; i < 40; i++) {
    expect(markedText(tester), isNull);
    await tab.let(tester, const Duration(milliseconds: 100));
  }
  tab.expectBackAt(tester, 1, narratedBlock);
}
