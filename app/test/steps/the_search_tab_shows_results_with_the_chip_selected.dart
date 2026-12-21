import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows results with the chip {'Mock Store'} selected
Future<void> theSearchTabShowsResultsWithTheChipSelected(
  WidgetTester tester,
  String param1,
) async {
  await showLibraryAndPluginResults(tester, param1);
  await tapChip(tester, param1);
  expect(chipIsSelected(tester, param1), isTrue);
}
