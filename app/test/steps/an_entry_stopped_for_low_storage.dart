import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: an entry stopped for low storage
Future<void> anEntryStoppedForLowStorage(WidgetTester tester) async {
  await failInBackground(tester, ['Dracula'], reason: 'low-storage');
}
