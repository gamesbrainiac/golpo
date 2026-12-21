import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';

/// Usage: the details call of {'Mock Store'} rejects with {'network'}
Future<void> theDetailsCallOfRejectsWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  bookScenario.detailsError = AcquisitionCallError(param2);
}
