import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row shows the literal text {'<b>Free</b> https://evil.example'}
Future<void> theRowShowsTheLiteralText(
  WidgetTester tester,
  String param1,
) async {
  expect(
    find.descendant(of: shownSearchRow, matching: find.text(param1)),
    findsOneWidget,
  );
}
