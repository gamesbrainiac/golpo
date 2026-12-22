import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/backup/backup_text.dart';

import '../support/backup_harness.dart';
import '../support/shell_harness.dart';

/// Usage: each has a descriptive label and a tap target of at least 44pt
Future<void> eachHasADescriptiveLabelAndATapTargetOfAtLeast44pt(
  WidgetTester tester,
) async {
  for (final (key, label) in [
    (backupExportKey, backupExportLabel),
    (backupImportKey, backupImportLabel),
  ]) {
    await revealInSettings(tester, find.byKey(key));
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel(label), findsOneWidget);
  }
  screenReaderHandle?.dispose();
  screenReaderHandle = null;
}
