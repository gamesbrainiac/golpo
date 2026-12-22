import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: the user opens notification settings
Future<void> theUserOpensNotificationSettings(WidgetTester tester) =>
    openNotificationSettings(tester);
