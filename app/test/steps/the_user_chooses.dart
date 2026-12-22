import 'package:flutter_test/flutter_test.dart';

import '../support/backup_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the user chooses {'Export library data'}
///
/// Opens Settings (with the backup fakes) when the app is not up yet, then
/// taps the control with that text.
Future<void> theUserChooses(WidgetTester tester, String text) async {
  await ensureBackupSettings(tester);
  final finder = find.text(text).first;
  await revealInSettings(tester, finder);
  await tester.tap(finder);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
