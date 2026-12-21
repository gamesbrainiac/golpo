import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the search field is empty
Future<void> theSearchFieldIsEmpty(WidgetTester tester) async {
  expect(searchFieldText(tester), isEmpty);
}
