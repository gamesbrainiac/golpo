import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the system asks for a permission
Future<void> theSystemAsksForAPermission(WidgetTester tester) async {
  testRecogniser
    ..supportNow = SpeechSupport.needsPermission
    ..supportAfterPrepare = SpeechSupport.permissionRefused;
  await openListeningSettings(tester);
}
