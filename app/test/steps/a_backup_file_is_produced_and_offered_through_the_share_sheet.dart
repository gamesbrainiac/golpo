import 'package:flutter_test/flutter_test.dart';

import '../support/backup_harness.dart';

/// Usage: a backup file is produced and offered through the share sheet
Future<void> aBackupFileIsProducedAndOfferedThroughTheShareSheet(
  WidgetTester tester,
) async {
  final s = backupScenario;
  expect(s.gateway.exports, 1);
  expect(s.share.shared, hasLength(1));
  final (path, mimeType, _) = s.share.shared.single;
  expect(path, endsWith('.zip'));
  expect(mimeType, 'application/zip');
}
