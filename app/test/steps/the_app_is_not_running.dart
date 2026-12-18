import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the app is not running
///
/// The test rig is ready (picker, documents, what other apps share), but the
/// app is not started: a later step starts it ("the app opens").
Future<void> theAppIsNotRunning(WidgetTester tester) async {
  importRig();
  expect(golpoAppPumped, isFalse);
}
