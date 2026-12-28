import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: an Android device that needs the microphone permission for its speech recognition
Future<void>
anAndroidDeviceThatNeedsTheMicrophonePermissionForItsSpeechRecognition(
  WidgetTester tester,
) async {
  showListeningSwitchOfAndroid();
  testRecogniser.supportNow = SpeechSupport.needsPermission;
  await openListeningSettings(tester);
}
