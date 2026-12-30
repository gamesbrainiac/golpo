import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on, and the system has no permission for Golpo
Future<void> theSwitchIsOnAndTheSystemHasNoPermissionForGolpo(
  WidgetTester tester,
) async {
  await openListeningTab(
    tester,
    shown: false,
    android: true,
    support: SpeechSupport.needsPermission,
  );
}
