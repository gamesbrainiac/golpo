import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: {3} entries need the same plugin sign-in
Future<void> entriesNeedTheSamePluginSignin(
  WidgetTester tester,
  num param1,
) async {
  await failInBackground(
    tester,
    [for (var i = 1; i <= param1; i++) 'Title $i'],
    reason: 'auth-required',
    fix: DownloadManager.signInFix,
  );
}
