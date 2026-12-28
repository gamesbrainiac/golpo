import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: listening is on, on an Android device whose recogniser once does not begin to read in time
Future<void>
listeningIsOnOnAnAndroidDeviceWhoseRecogniserOnceDoesNotBeginToReadInTime(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester, android: true);
  final works = tab.recogniser.answer;
  tab.recogniser.answer = (_) {
    tab.recogniser.answer = works;
    return const SpeechWindowFailed(
      SpeechWindowFailure.notStarted,
      cause: 'pipe-not-read',
    );
  };
}
