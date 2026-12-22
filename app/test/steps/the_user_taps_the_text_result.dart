import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user taps the text result {'Dracula'}
Future<void> theUserTapsTheTextResult(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(searchRowFinder(param1));
  await tester.pumpAndSettle();
}
