import 'package:flutter_test/flutter_test.dart';

/// Usage: it shows no secure-storage line
Future<void> itShowsNoSecurestorageLine(WidgetTester tester) async {
  expect(
    find.text('Stores sign-in tokens securely on this device'),
    findsNothing,
  );
}
