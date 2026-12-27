import 'package:flutter_test/flutter_test.dart';

import '../support/listening_harness.dart';

/// Usage: the listener turns the switch on
Future<void> theListenerTurnsTheSwitchOn(WidgetTester tester) =>
    tapListeningSwitch(tester);
