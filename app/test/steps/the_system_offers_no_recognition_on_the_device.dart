import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the system offers no recognition on the device
Future<void> theSystemOffersNoRecognitionOnTheDevice(
  WidgetTester tester,
) async {
  testRecogniser.supportNow = SpeechSupport.deviceUnsupported;
  await openListeningSettings(tester);
}
