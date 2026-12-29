import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener was never asked, on an Android device without the permission and the language data
Future<void>
theListenerWasNeverAskedOnAnAndroidDeviceWithoutThePermissionAndTheLanguageData(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(
    tester,
    on: null,
    android: true,
    support: SpeechSupport.needsPermission,
  );
  tab.recogniser.supportAfterPrepare = SpeechSupport.needsDownload;
}
