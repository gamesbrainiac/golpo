import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows results from the library and from {'Mock Store'}
Future<void> theSearchTabShowsResultsFromTheLibraryAndFrom(
  WidgetTester tester,
  String param1,
) => showLibraryAndPluginResults(tester, param1);
