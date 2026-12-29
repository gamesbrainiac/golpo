import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener was never asked, on a device that cannot listen to this text
Future<void> theListenerWasNeverAskedOnADeviceThatCannotListenToThisText(
  WidgetTester tester,
) async {
  await openListeningTab(
    tester,
    on: null,
    shown: false,
    support: SpeechSupport.languageUnsupported,
  );
}
