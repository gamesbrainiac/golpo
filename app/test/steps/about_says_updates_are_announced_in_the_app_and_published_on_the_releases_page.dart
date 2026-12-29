import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/about_harness.dart';

/// Usage: About says updates are announced in the app and published on the releases page
Future<void> aboutSaysUpdatesAreAnnouncedInTheAppAndPublishedOnTheReleasesPage(
  WidgetTester tester,
) async {
  expect(find.byKey(const ValueKey('about-update-path')), findsOneWidget);
  expect(
    aboutTexts(tester),
    contains(
      'Updates are announced in the app and published on the releases page.',
    ),
  );
}
