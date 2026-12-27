import 'package:flutter_test/flutter_test.dart';

import '../support/listening_attempts_harness.dart';

/// Usage: the listener opens the last attempts in Settings
Future<void> theListenerOpensTheLastAttemptsInSettings(WidgetTester tester) =>
    openListeningAttempts(tester);
