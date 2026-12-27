import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the balance {'9 credits'} is shown
///
/// Turns the screen reader off.
Future<void> theBalanceIsShown(WidgetTester tester, String param1) async {
  expect(find.text(param1), findsOneWidget);
  releaseScreenReader();
}
