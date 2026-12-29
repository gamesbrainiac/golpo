import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/about_harness.dart';

/// Usage: About says it was installed directly
Future<void> aboutSaysItWasInstalledDirectly(WidgetTester tester) async {
  expect(find.byKey(const ValueKey('about-install-source')), findsOneWidget);
  expect(
    aboutTexts(tester),
    contains('Installed directly from a downloaded file.'),
  );
}
