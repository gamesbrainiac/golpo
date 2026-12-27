import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: the user taps the empty area below the search field
Future<void> theUserTapsTheEmptyAreaBelowTheSearchField(
  WidgetTester tester,
) async {
  await tester.tapAt(emptyAreaOfSearch(tester));
  await tester.pumpAndSettle();
}
