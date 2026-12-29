import 'package:flutter_test/flutter_test.dart';

import '../support/listening_harness.dart';

/// Usage: the listener opens Settings for the first time
Future<void> theListenerOpensSettingsForTheFirstTime(WidgetTester tester) =>
    openListeningSettings(tester, asInstalled: true);
