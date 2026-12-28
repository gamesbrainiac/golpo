import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening is on, on an Android device whose recogniser never begins to read
Future<void> listeningIsOnOnAnAndroidDeviceWhoseRecogniserNeverBeginsToRead(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester, android: true);
  var misses = 0;
  // What the native side answers (WindowRun.kt, whose own tests count).
  tab.recogniser.answer = (_) {
    if (++misses < 3) {
      return const SpeechWindowFailed(
        SpeechWindowFailure.notStarted,
        cause: 'pipe-not-read',
      );
    }
    tab.recogniser.supportNow = SpeechSupport.microphoneRisk;
    return const SpeechWindowFailed(
      SpeechWindowFailure.notReady,
      cause: 'pipe-not-read',
    );
  };
}
