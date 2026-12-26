import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: a screen reader reads the notification actions
Future<void> aScreenReaderReadsTheNotificationActions(WidgetTester tester) =>
    privacyWorld.showAllSurfaces();
