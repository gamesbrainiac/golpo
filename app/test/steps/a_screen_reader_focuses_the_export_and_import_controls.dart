import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';

import '../support/backup_harness.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the export and import controls
///
/// Turns semantics on and brings both controls on screen.
Future<void> aScreenReaderFocusesTheExportAndImportControls(
  WidgetTester tester,
) async {
  screenReaderHandle ??= tester.ensureSemantics();
  await ensureBackupSettings(tester);
  await revealInSettings(tester, find.byKey(backupExportKey));
  await revealInSettings(tester, find.byKey(backupImportKey));
}
