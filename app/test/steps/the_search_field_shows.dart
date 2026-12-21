import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the search field shows {'dracula'}
Future<void> theSearchFieldShows(WidgetTester tester, String param1) async {
  expect(searchFieldText(tester), param1);
}
