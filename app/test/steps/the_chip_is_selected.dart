import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the chip {'All'} is selected
Future<void> theChipIsSelected(WidgetTester tester, String param1) async {
  expect(chipIsSelected(tester, param1), isTrue);
}
