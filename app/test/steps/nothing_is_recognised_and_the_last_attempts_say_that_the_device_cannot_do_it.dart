import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_attempts_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: nothing is recognised, and the last attempts say that the device cannot do it
Future<void> nothingIsRecognisedAndTheLastAttemptsSayThatTheDeviceCannotDoIt(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.recogniser.requests, isEmpty);
  expect(tab.seen, isEmpty);
  expect(
    attemptLines(tab.attempts.first).first,
    'Reason: this device has no speech recognition of its own',
  );
}
