import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user scans a QR code with the package URL {'https://plugins.example.org/mock-store.golpo'}
Future<void> theUserScansAQrCodeWithThePackageUrl(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.qrText = param1;
  await tester.ensureVisible(find.byKey(installQrButtonKey));
  await tester.tap(find.byKey(installQrButtonKey));
  // The install waits for the consent sheet, so the screen never settles.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}
