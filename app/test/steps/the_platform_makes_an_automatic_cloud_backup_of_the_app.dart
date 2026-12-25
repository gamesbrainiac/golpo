import 'package:flutter_test/flutter_test.dart';

import '../support/backup_rules.dart';

/// The rules the platform reads for an automatic cloud backup (Auto Backup
/// on Android 11 and lower, cloud backup on 12 and higher).
Map<String, Set<String>> cloudBackupRules = {};

/// Usage: the platform makes an automatic cloud backup of the app
Future<void> thePlatformMakesAnAutomaticCloudBackupOfTheApp(
  WidgetTester tester,
) async {
  final all = BackupRules.sections();
  cloudBackupRules = {
    'backup_rules': all['backup_rules']!,
    'cloud-backup': all['cloud-backup']!,
  };
}
