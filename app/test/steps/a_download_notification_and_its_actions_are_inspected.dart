import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: a download notification and its actions are inspected
Future<void> aDownloadNotificationAndItsActionsAreInspected(
  WidgetTester tester,
) => privacyWorld.showAllSurfaces();
