import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/about_harness.dart';

/// Usage: About says updates arrive through the AltStore source
Future<void> aboutSaysUpdatesArriveThroughTheAltstoreSource(
  WidgetTester tester,
) async {
  expect(find.byKey(const ValueKey('about-update-path')), findsOneWidget);
  expect(
    aboutTexts(tester),
    contains('Updates arrive through the AltStore source.'),
  );
}
