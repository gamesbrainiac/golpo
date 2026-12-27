import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the device supports recognition in the text's language and the language data is there
Future<void>
theDeviceSupportsRecognitionInTheTextsLanguageAndTheLanguageDataIsThere(
  WidgetTester tester,
) async {
  testRecogniser.supportNow = SpeechSupport.ready;
  await openListeningSettings(tester);
}
