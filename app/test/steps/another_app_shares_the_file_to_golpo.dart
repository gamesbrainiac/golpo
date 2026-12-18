import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/shell_harness.dart';

/// Usage: another app shares the file {'chapter.m4a'} to Golpo
///
/// The file is a document the sender grants a temporary read permission for.
/// While the app is not running it is carried by the launching intent (and
/// imported when "the app opens"); in a running app it arrives as a new
/// intent and the import is waited for.
Future<void> anotherAppSharesTheFileToGolpo(
  WidgetTester tester,
  String name,
) async {
  final rig = importRig();
  final file = rig.shareable(name);
  if (!golpoAppPumped) {
    rig.incoming.initial = [...rig.incoming.initial, file];
    return;
  }
  await runImport(tester, () async {
    rig.incoming.deliver([file]);
    await tester.pump();
  });
}
