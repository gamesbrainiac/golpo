import 'package:flutter_test/flutter_test.dart';

import '../support/restore_harness.dart';

/// Usage: the app restores state
Future<void> theAppRestoresState(WidgetTester tester) async {
  await openAppAndAwaitRestore(tester);
}
