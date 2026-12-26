import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: any download notification or Live Activity is shown
Future<void> anyDownloadNotificationOrLiveActivityIsShown(
  WidgetTester tester,
) => privacyWorld.showAllSurfaces();
