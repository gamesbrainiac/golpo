import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the device runs in a language it cannot recognise and a linked text is in a language that is ready
Future<void>
theDeviceRunsInALanguageItCannotRecogniseAndALinkedTextIsInALanguageThatIsReady(
  WidgetTester tester,
) async {
  // The tests run the device in en-US; the text is English from Britain.
  supportByLanguage['en-US'] = SpeechSupport.languageUnsupported;
  supportByLanguage['en-GB'] = SpeechSupport.ready;
  await linkTextInLanguage('en-GB');
  await openListeningSettings(tester);
}
