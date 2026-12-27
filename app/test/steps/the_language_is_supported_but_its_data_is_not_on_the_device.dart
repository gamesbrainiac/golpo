import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the language is supported but its data is not on the device
Future<void> theLanguageIsSupportedButItsDataIsNotOnTheDevice(
  WidgetTester tester,
) async {
  testRecogniser
    ..supportNow = SpeechSupport.needsDownload
    ..supportAfterPrepare = SpeechSupport.ready;
  await openListeningSettings(tester);
}
