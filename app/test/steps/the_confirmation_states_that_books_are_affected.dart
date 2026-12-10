import 'package:flutter_test/flutter_test.dart';

import '../support/delete_checks.dart';

/// Usage: the confirmation states that {3} books are affected
Future<void> theConfirmationStatesThatBooksAreAffected(
  WidgetTester tester,
  num param1,
) async {
  expect(confirmationText(tester), contains('${param1.round()} books'));
}
