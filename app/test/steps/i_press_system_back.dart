import 'package:flutter_test/flutter_test.dart';

/// Usage: I press system back
Future<void> iPressSystemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
