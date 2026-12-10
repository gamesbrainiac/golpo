import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Dune'} is still listed
Future<void> theRowOfIsStillListed(WidgetTester tester, String param1) async {
  expect(bookRowFinder(param1), findsOneWidget);
}
