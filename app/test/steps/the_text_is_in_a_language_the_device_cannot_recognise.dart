import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the text is in a language the device cannot recognise
Future<void> theTextIsInALanguageTheDeviceCannotRecognise(
  WidgetTester tester,
) async {
  await openListeningTab(
    tester,
    shown: false,
    language: 'cy',
    support: SpeechSupport.languageUnsupported,
  );
}
