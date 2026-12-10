import 'package:flutter_test/flutter_test.dart';

import '../support/restore_harness.dart';

/// Usage: the process was killed
///
/// The killed process had paused the last book at 10:00 at 1.5x; only what
/// it flushed is in the library, and the app is not running.
Future<void> theProcessWasKilled(WidgetTester tester) async {
  await seedLastPlayedBook();
}
