import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: searching for {'Dune'} finds the book {'Dune'} in the library
Future<void> searchingForFindsTheBookInTheLibrary(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await typeQuery(tester, param1);
  expect(sectionHolds(tester, 'library', param2), isTrue);
}
