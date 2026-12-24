import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: it lists {'TorBox API key'} and {'Premiumize API key'} under {'Keys you can enter'}
///
/// Each label is on the consent screen once, and sits below the heading.
Future<void> itListsAndUnder(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final heading = find.text(param3);
  expect(heading, findsOneWidget, reason: param3);
  final headingTop = tester.getTopLeft(heading).dy;
  for (final label in [param1, param2]) {
    final finder = find.text(label);
    expect(finder, findsOneWidget, reason: label);
    expect(
      tester.getTopLeft(finder).dy,
      greaterThan(headingTop),
      reason: label,
    );
  }
}
