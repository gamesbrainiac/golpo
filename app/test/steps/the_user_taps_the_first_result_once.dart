import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user taps the first result once
Future<void> theUserTapsTheFirstResultOnce(WidgetTester tester) async {
  await tester.tap(searchRowFinder('Dracula 0'));
  await tester.pumpAndSettle();
}
