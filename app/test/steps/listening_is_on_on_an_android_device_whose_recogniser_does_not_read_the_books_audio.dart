import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening is on, on an Android device whose recogniser does not read the book's audio
Future<void>
listeningIsOnOnAnAndroidDeviceWhoseRecogniserDoesNotReadTheBooksAudio(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester, android: true);
  tab.recogniser.answer = (_) {
    // From now on the device answers so (ListeningDesk.kt).
    tab.recogniser.supportNow = SpeechSupport.microphoneRisk;
    return const SpeechWindowFailed(
      SpeechWindowFailure.notReady,
      cause: 'pipe-not-read',
    );
  };
}
