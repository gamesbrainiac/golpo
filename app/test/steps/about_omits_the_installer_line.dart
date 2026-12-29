import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/about_harness.dart';

/// Usage: About omits the installer line
Future<void> aboutOmitsTheInstallerLine(WidgetTester tester) async {
  expect(find.byKey(const ValueKey('about-install-source')), findsNothing);
  expect(aboutTexts(tester).where((t) => t.startsWith('Installed ')), isEmpty);
}
