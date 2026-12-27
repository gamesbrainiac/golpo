import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the system could recognise the language only through a server
Future<void> theSystemCouldRecogniseTheLanguageOnlyThroughAServer(
  WidgetTester tester,
) async {
  // The port answers "not on this device": it never offers the server's way.
  await openListeningTab(tester, support: SpeechSupport.deviceUnsupported);
}
