import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the user lets go
Future<void> theUserLetsGo(WidgetTester tester) async {
  await letGo(tester);
}
