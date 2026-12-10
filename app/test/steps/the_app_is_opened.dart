import 'package:flutter_test/flutter_test.dart';

import '../support/restore_harness.dart';

/// Usage: the app is opened
Future<void> theAppIsOpened(WidgetTester tester) async {
  await openAppAndAwaitRestore(tester);
}
