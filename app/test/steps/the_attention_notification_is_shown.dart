import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the attention notification is shown
Future<void> theAttentionNotificationIsShown(WidgetTester tester) =>
    settleOutcome(tester);
