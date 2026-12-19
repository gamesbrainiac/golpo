import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the process is killed and the app restarts
///
/// The app is closed (its provider scope, engine and timer go with it) and
/// a fresh one starts on the same library. Nothing of the timer is stored.
Future<void> theProcessIsKilledAndTheAppRestarts(WidgetTester tester) =>
    restartGolpoApp(tester);
