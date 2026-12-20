import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app restarts
///
/// Closes the app and starts a fresh one on the same preferences. The
/// scenario's later steps reopen the screen they need.
Future<void> theAppRestarts(WidgetTester tester) => restartGolpoApp(tester);
