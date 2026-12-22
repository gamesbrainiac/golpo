import 'package:flutter_test/flutter_test.dart';

import '../support/backup_harness.dart';

/// Usage: the library is not empty
///
/// The backup section's gateway reports items in the library; the Settings
/// screen is open.
Future<void> theLibraryIsNotEmpty(WidgetTester tester) async {
  backupScenario.gateway.items = 2;
  await ensureBackupSettings(tester);
}
