import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: the notification settings are open
///
/// Opens Settings and scrolls to the Notifications section, as a user does.
Future<void> theNotificationSettingsAreOpen(WidgetTester tester) =>
    openNotificationSettings(tester);
