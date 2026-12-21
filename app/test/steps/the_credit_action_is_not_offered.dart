import 'package:flutter_test/flutter_test.dart';

/// Usage: the credit action is not offered
Future<void> theCreditActionIsNotOffered(WidgetTester tester) async {
  expect(find.textContaining('Use '), findsNothing);
}
