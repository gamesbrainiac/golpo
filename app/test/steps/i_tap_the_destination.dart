import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: I tap the {'Settings'} destination
Future<void> iTapTheDestination(WidgetTester tester, String destination) async {
  await tester.tap(destinationLabel(destination));
  await tester.pumpAndSettle();
}
