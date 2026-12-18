import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the app opens
///
/// During a scripted import this brings the app back from the background.
/// When the app was not running it starts it, with what another app shared
/// before in the launching intent, and waits for the import that causes.
Future<void> theAppOpens(WidgetTester tester) async {
  if (bddBatch != null) {
    importRig().lifecycle.go(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 500));
    return;
  }
  if (golpoAppPumped) return;
  final rig = importRig();
  await runImport(
    tester,
    () =>
        pumpGolpoApp(tester, overrides: rig.overridesWithScript, settle: false),
  );
}
