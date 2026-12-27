import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user drags the results
Future<void> theUserDragsTheResults(WidgetTester tester) async {
  await tester.drag(searchRowFinder('Dracula 0'), const Offset(0, -60));
  await tester.pumpAndSettle();
}
