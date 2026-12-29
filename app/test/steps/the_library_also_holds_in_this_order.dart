import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the library also holds {'Anna, Walden'} in this order
Future<void> theLibraryAlsoHoldsInThisOrder(
  WidgetTester tester,
  String param1,
) async {
  await seedLevel(param1);
}
