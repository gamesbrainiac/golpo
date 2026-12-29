import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user chooses the package file {'mock-store.golpo'}
Future<void> theUserChoosesThePackageFile(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.pickedFile = param1;
  await tester.dragUntilVisible(
    find.byKey(installFileButtonKey),
    find.bySubtype<ListView>().first,
    const Offset(0, -100),
  );
  await tester.ensureVisible(find.byKey(installFileButtonKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(installFileButtonKey));
  // The install waits for the consent sheet, so the screen never settles.
  await tester.pump();
  await tester.pump(consentArmDelay);
  final source = pluginScenario.installedSources.single;
  expect(source.kind, InstallSourceKind.file);
  expect(source.origin, param1);
}
