import 'package:flutter_test/flutter_test.dart';

import '../support/book_detail_harness.dart';

/// Usage: the details call of {'Mock Store'} has not resolved
Future<void> theDetailsCallOfHasNotResolved(
  WidgetTester tester,
  String param1,
) async {
  bookScenario.holdDetails();
}
