import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/ai_server_harness.dart';
import '../support/settings_overview_harness.dart';

/// Usage: the state of a section cannot be read
Future<void> theStateOfASectionCannotBeRead(WidgetTester tester) async {
  await openFullOverview(
    tester,
    aiAddress: homeAddress,
    storageFailure: SecureStoreFailure.locked,
  );
}
