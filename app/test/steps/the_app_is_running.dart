import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the app is running
///
/// Pumps the app with a fake file picker (that stays open until a step
/// answers it) and records which books the library holds, for "the library
/// is unchanged".
Future<void> theAppIsRunning(WidgetTester tester) async {
  final rig = importRig()..picker.holdOpen = true;
  await pumpGolpoApp(tester, overrides: rig.overridesWithScript);
  libraryBaseline = await currentLibraryIds(tester);
  addTearDown(() => libraryBaseline = null);
}
