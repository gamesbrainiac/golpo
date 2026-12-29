import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/about_harness.dart';

/// Usage: About shows the source address
Future<void> aboutShowsTheSourceAddress(WidgetTester tester) async {
  expect(find.byKey(const ValueKey('about-source-address')), findsOneWidget);
  expect(
    aboutTexts(tester),
    contains(
      'AltStore source address: https://raw.githubusercontent.com/gamesbrainiac/golpo-releases/main/altstore/source.json',
    ),
  );
}
