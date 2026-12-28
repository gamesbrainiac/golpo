import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening is on, on an Android device where another app begins to record
Future<void> listeningIsOnOnAnAndroidDeviceWhereAnotherAppBeginsToRecord(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester, android: true);
  tab.recogniser.answer = (_) => const SpeechWindowFailed(
    SpeechWindowFailure.otherRecording,
    cause: 'recording-of-another-app',
  );
}
