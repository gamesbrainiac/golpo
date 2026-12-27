import 'package:flutter_test/flutter_test.dart';

import '../support/listening_harness.dart';

/// Usage: the listener refuses it
///
/// Turning the switch on makes the system ask (`prepare`); the fake answers
/// as the system does when the listener says no.
Future<void> theListenerRefusesIt(WidgetTester tester) async {
  await tapListeningSwitch(tester);
  expect(testRecogniser.prepared, ['en-US']);
}
